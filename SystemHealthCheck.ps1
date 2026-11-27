<#PSScriptInfo

.VERSION 3.1.2

.GUID 842a8b56-a4d0-4cad-8f89-55d9e27a28b8

.AUTHOR waresoft

.COMPANYNAME waresoft

.COPYRIGHT (c) 2026 waresoft. All rights reserved.

.TAGS PowerShell PowerShell7 Windows Windows11 Windows10 FluentUI WPF GUI HealthCheck Diagnostics Maintenance Cleanup Security Defender SMART Monitoring Automation SysAdmin

.LICENSEURI https://opensource.org/licenses/MIT

.PROJECTURI https://github.com/2civics/System-Health-Check

.RELEASENOTES
v3.1.2
- Separated the sidebar action into two buttons: "Re-Run Audit (Read-Only)" and "Clean & Optimize".
- Changed startup behavior to run a read-only audit only (previews estimated reclaimable space and checks current Defender signature status without deleting files, flushing caches, optimizing drives, or updating signatures).
- Added automatic Windows Dark/Light mode detection on startup via AppsUseLightTheme while keeping the manual theme toggle button.
- Updated Overview KPI tile, Maintenance header, and clipboard summary to dynamically distinguish between "Reclaimable Space" (audit) and "Space Reclaimed" (cleanup).
- Added button lock while a task is running, plus automatic navigation to the Maintenance tab and completion toast after "Clean & Optimize".

#>

# Preserve current PowerShell host (pwsh.exe for PS 7.x, powershell.exe for PS 5.1)

# Preserve current PowerShell host (pwsh.exe for PS 7.x, powershell.exe for PS 5.1)

<#
.DESCRIPTION
    Zero-dependency Fluent UI PowerShell WPF app (PS 5.1 & 7.x) for Windows 10/11. Runs non-blocking hardware, SMART storage, DISM, event log, and 12-point security matrix audits (TPM 2.0, Secure Boot, VBS, HVCI, LSA, BitLocker, Defender) with a 0-100 Health Score, Dark/Light themes, safe age-filtered cleanup, SSD TRIM, and Defender signature updates.
#>

$hostExe = (Get-Process -Id $PID).Path
if (-not $hostExe) {
    $hostExe = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
}

# Auto-elevate to Administrator (hidden window, -STA for WPF compatibility in PS 7.x)
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process -FilePath $hostExe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$PSCommandPath`"" -Verb RunAs -WindowStyle Hidden
    exit
}

# Ensure STA apartment for WPF if invoked from an already-elevated MTA host (PS 7 default)
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    Start-Process -FilePath $hostExe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$PSCommandPath`"" -WindowStyle Hidden
    exit
}

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# =======================================================================
# DETECT WINDOWS VERSION & THEME PREFERENCE BEFORE RENDERING UI
# =======================================================================
$osBoot = Get-CimInstance Win32_OperatingSystem -Property Caption, BuildNumber -ErrorAction SilentlyContinue
$osBuildNum = if ($osBoot -and $osBoot.BuildNumber) { [int]$osBoot.BuildNumber } else { [Environment]::OSVersion.Version.Build }
$osDisplayName = if ($osBoot -and $osBoot.Caption) {
    ($osBoot.Caption -replace '^Microsoft\s+', '').Trim()
} elseif ($osBuildNum -ge 22000) {
    'Windows 11'
} else {
    'Windows 10'
}
$psVerTag = "PS $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)"

$appsLight = (Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme
$initialDark = ($appsLight -ne 1)

# =======================================================================
# WIN32 / DWM NATIVE WINDOWS 10 & 11 INTEGRATION
# =======================================================================
$winNativeCode = @"
using System;
using System.Runtime.InteropServices;

public static class WinDwmNative {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    [DllImport("kernel32.dll")]
    public static extern IntPtr GetConsoleWindow();

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    public static void ApplyWinChrome(IntPtr hwnd, bool darkMode, int buildNumber) {
        int dark = darkMode ? 1 : 0;
        if (DwmSetWindowAttribute(hwnd, 20, ref dark, sizeof(int)) != 0) {
            DwmSetWindowAttribute(hwnd, 19, ref dark, sizeof(int));
        }
        if (buildNumber >= 22000) {
            int corner = 2;
            DwmSetWindowAttribute(hwnd, 33, ref corner, sizeof(int));
        }
    }

    public static void SetConsoleVisible(bool visible) {
        IntPtr h = GetConsoleWindow();
        if (h != IntPtr.Zero) {
            ShowWindow(h, visible ? 5 : 0);
        }
    }
}
"@
if (-not ('WinDwmNative' -as [type])) {
    Add-Type -TypeDefinition $winNativeCode -ErrorAction SilentlyContinue
}

try { [WinDwmNative]::SetConsoleVisible($false) } catch {}

# =======================================================================
# ISOLATED THEME DICTIONARIES (SAFE ATOMIC SWAP)
# =======================================================================
$darkDictXml = @"
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
    <SolidColorBrush x:Key="AppBgBrush"          Color="#202020"/>
    <SolidColorBrush x:Key="SidebarBgBrush"      Color="#1A1A1C"/>
    <SolidColorBrush x:Key="CardBgBrush"         Color="#2B2B2E"/>
    <SolidColorBrush x:Key="CardAltBrush"        Color="#323236"/>
    <SolidColorBrush x:Key="CardBorderBrush"     Color="#3C3C40"/>
    <SolidColorBrush x:Key="DividerBrush"        Color="#35353A"/>
    <SolidColorBrush x:Key="TextPrimaryBrush"    Color="#FFFFFF"/>
    <SolidColorBrush x:Key="TextSecondaryBrush"  Color="#C5C5C9"/>
    <SolidColorBrush x:Key="TextMutedBrush"      Color="#8B8B92"/>
    <SolidColorBrush x:Key="AccentBrush"         Color="#60CDFF"/>
    <SolidColorBrush x:Key="AccentFillBrush"     Color="#0067C0"/>
    <SolidColorBrush x:Key="TrackBrush"          Color="#3E3E44"/>
    <SolidColorBrush x:Key="OkBgBrush"           Color="#1B3324"/>
    <SolidColorBrush x:Key="OkFgBrush"           Color="#6CCB5F"/>
    <SolidColorBrush x:Key="WarnBgBrush"         Color="#3A3018"/>
    <SolidColorBrush x:Key="WarnFgBrush"         Color="#FCE100"/>
    <SolidColorBrush x:Key="BadBgBrush"          Color="#3E1E22"/>
    <SolidColorBrush x:Key="BadFgBrush"          Color="#FF99A4"/>
    <SolidColorBrush x:Key="InfoBgBrush"         Color="#1B3044"/>
    <SolidColorBrush x:Key="InfoFgBrush"         Color="#60CDFF"/>
</ResourceDictionary>
"@

$lightDictXml = @"
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
    <SolidColorBrush x:Key="AppBgBrush"          Color="#F3F3F3"/>
    <SolidColorBrush x:Key="SidebarBgBrush"      Color="#EBEBED"/>
    <SolidColorBrush x:Key="CardBgBrush"         Color="#FFFFFF"/>
    <SolidColorBrush x:Key="CardAltBrush"        Color="#F7F7F9"/>
    <SolidColorBrush x:Key="CardBorderBrush"     Color="#E0E0E5"/>
    <SolidColorBrush x:Key="DividerBrush"        Color="#E4E4E8"/>
    <SolidColorBrush x:Key="TextPrimaryBrush"    Color="#1A1A1A"/>
    <SolidColorBrush x:Key="TextSecondaryBrush"  Color="#4A4A52"/>
    <SolidColorBrush x:Key="TextMutedBrush"      Color="#6E6E76"/>
    <SolidColorBrush x:Key="AccentBrush"         Color="#0067C0"/>
    <SolidColorBrush x:Key="AccentFillBrush"     Color="#0067C0"/>
    <SolidColorBrush x:Key="TrackBrush"          Color="#DEDEE3"/>
    <SolidColorBrush x:Key="OkBgBrush"           Color="#DFF6DD"/>
    <SolidColorBrush x:Key="OkFgBrush"           Color="#107C10"/>
    <SolidColorBrush x:Key="WarnBgBrush"         Color="#FFF4CE"/>
    <SolidColorBrush x:Key="WarnFgBrush"         Color="#8A5C00"/>
    <SolidColorBrush x:Key="BadBgBrush"          Color="#FDE7E9"/>
    <SolidColorBrush x:Key="BadFgBrush"          Color="#C42B1C"/>
    <SolidColorBrush x:Key="InfoBgBrush"         Color="#E5F1FB"/>
    <SolidColorBrush x:Key="InfoFgBrush"         Color="#005FB8"/>
</ResourceDictionary>
"@

$script:DarkDict  = [Windows.Markup.XamlReader]::Parse($darkDictXml)
$script:LightDict = [Windows.Markup.XamlReader]::Parse($lightDictXml)

# =======================================================================
# FLUENT UI XAML DEFINITION
# =======================================================================
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        x:Name="MainWindow"
        Title="System Health &amp; Maintenance"
        Width="1180" Height="780" MinWidth="980" MinHeight="640"
        WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI Variable Text, Segoe UI"
        Background="{DynamicResource AppBgBrush}"
        Foreground="{DynamicResource TextPrimaryBrush}">

    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="46" ResizeBorderThickness="6" GlassFrameThickness="1" UseAeroCaptionButtons="False" CornerRadius="0"/>
    </WindowChrome.WindowChrome>

    <Window.Resources>
        <ResourceDictionary>
            <ResourceDictionary.MergedDictionaries>
                <ResourceDictionary>
                    <SolidColorBrush x:Key="AppBgBrush"          Color="#202020"/>
                    <SolidColorBrush x:Key="SidebarBgBrush"      Color="#1A1A1C"/>
                    <SolidColorBrush x:Key="CardBgBrush"         Color="#2B2B2E"/>
                    <SolidColorBrush x:Key="CardAltBrush"        Color="#323236"/>
                    <SolidColorBrush x:Key="CardBorderBrush"     Color="#3C3C40"/>
                    <SolidColorBrush x:Key="DividerBrush"        Color="#35353A"/>
                    <SolidColorBrush x:Key="TextPrimaryBrush"    Color="#FFFFFF"/>
                    <SolidColorBrush x:Key="TextSecondaryBrush"  Color="#C5C5C9"/>
                    <SolidColorBrush x:Key="TextMutedBrush"      Color="#8B8B92"/>
                    <SolidColorBrush x:Key="AccentBrush"         Color="#60CDFF"/>
                    <SolidColorBrush x:Key="AccentFillBrush"     Color="#0067C0"/>
                    <SolidColorBrush x:Key="TrackBrush"          Color="#3E3E44"/>
                    <SolidColorBrush x:Key="OkBgBrush"           Color="#1B3324"/>
                    <SolidColorBrush x:Key="OkFgBrush"           Color="#6CCB5F"/>
                    <SolidColorBrush x:Key="WarnBgBrush"         Color="#3A3018"/>
                    <SolidColorBrush x:Key="WarnFgBrush"         Color="#FCE100"/>
                    <SolidColorBrush x:Key="BadBgBrush"          Color="#3E1E22"/>
                    <SolidColorBrush x:Key="BadFgBrush"          Color="#FF99A4"/>
                    <SolidColorBrush x:Key="InfoBgBrush"         Color="#1B3044"/>
                    <SolidColorBrush x:Key="InfoFgBrush"         Color="#60CDFF"/>
                </ResourceDictionary>
            </ResourceDictionary.MergedDictionaries>

            <Style x:Key="NavButtonStyle" TargetType="RadioButton">
                <Setter Property="Foreground" Value="{DynamicResource TextPrimaryBrush}"/>
                <Setter Property="Opacity" Value="0.74"/>
                <Setter Property="Background" Value="Transparent"/>
                <Setter Property="FontSize" Value="13.5"/>
                <Setter Property="Height" Value="40"/>
                <Setter Property="Margin" Value="8,2"/>
                <Setter Property="Cursor" Value="Hand"/>
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="RadioButton">
                            <Grid>
                                <Border x:Name="ActiveBg" Background="#1D888888" CornerRadius="6" Opacity="0"/>
                                <Border x:Name="HoverBg"  Background="#12888888" CornerRadius="6" Opacity="0"/>
                                <Border Padding="10,0">
                                    <Grid>
                                        <Border x:Name="Pill" Width="3" Height="18" CornerRadius="1.5" HorizontalAlignment="Left"
                                                Background="{DynamicResource AccentBrush}" Visibility="Collapsed" Margin="-4,0,0,0"/>
                                        <ContentPresenter VerticalAlignment="Center" Margin="8,0,0,0"/>
                                    </Grid>
                                </Border>
                            </Grid>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter TargetName="HoverBg" Property="Opacity" Value="1"/>
                                    <Setter Property="Opacity" Value="0.95"/>
                                </Trigger>
                                <Trigger Property="IsChecked" Value="True">
                                    <Setter TargetName="ActiveBg" Property="Opacity" Value="1"/>
                                    <Setter TargetName="Pill" Property="Visibility" Value="Visible"/>
                                    <Setter Property="Opacity" Value="1.0"/>
                                    <Setter Property="FontWeight" Value="SemiBold"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Style>

            <Style x:Key="FluentBtnStyle" TargetType="Button">
                <Setter Property="Background" Value="{DynamicResource CardAltBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource TextPrimaryBrush}"/>
                <Setter Property="BorderBrush" Value="{DynamicResource CardBorderBrush}"/>
                <Setter Property="BorderThickness" Value="1"/>
                <Setter Property="Padding" Value="14,7"/>
                <Setter Property="FontSize" Value="12.5"/>
                <Setter Property="Cursor" Value="Hand"/>
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="Button">
                            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6">
                                <Grid>
                                    <Border x:Name="HoverBg" Background="#1A888888" CornerRadius="5" Opacity="0"/>
                                    <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
                                </Grid>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter TargetName="HoverBg" Property="Opacity" Value="1"/>
                                </Trigger>
                                <Trigger Property="IsEnabled" Value="False">
                                    <Setter Property="Opacity" Value="0.5"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Style>

            <Style x:Key="AccentBtnStyle" TargetType="Button">
                <Setter Property="Background" Value="{DynamicResource AccentFillBrush}"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
                <Setter Property="Padding" Value="14,8"/>
                <Setter Property="FontSize" Value="12.5"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
                <Setter Property="Cursor" Value="Hand"/>
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="Button">
                            <Border Background="{TemplateBinding Background}" CornerRadius="6">
                                <Grid>
                                    <Border x:Name="HoverBg" Background="#22FFFFFF" CornerRadius="6" Opacity="0"/>
                                    <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Grid>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter TargetName="HoverBg" Property="Opacity" Value="1"/>
                                </Trigger>
                                <Trigger Property="IsEnabled" Value="False">
                                    <Setter Property="Opacity" Value="0.5"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Style>

            <Style x:Key="CaptionBtnStyle" TargetType="Button">
                <Setter Property="Width" Value="46"/>
                <Setter Property="Height" Value="34"/>
                <Setter Property="Background" Value="Transparent"/>
                <Setter Property="Foreground" Value="{DynamicResource TextPrimaryBrush}"/>
                <Setter Property="BorderThickness" Value="0"/>
                <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
                <Setter Property="FontSize" Value="10"/>
                <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="Button">
                            <Grid Background="Transparent">
                                <Border x:Name="HoverBg" Background="#22888888" Opacity="0"/>
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Grid>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter TargetName="HoverBg" Property="Opacity" Value="1"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Style>

            <Style x:Key="CloseBtnStyle" TargetType="Button" BasedOn="{StaticResource CaptionBtnStyle}">
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="Button">
                            <Grid Background="Transparent">
                                <Border x:Name="HoverBg" Background="#C42B1C" Opacity="0"/>
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Grid>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True">
                                    <Setter TargetName="HoverBg" Property="Opacity" Value="1"/>
                                    <Setter Property="Foreground" Value="#FFFFFF"/>
                                </Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Style>

            <Style x:Key="CardStyle" TargetType="Border">
                <Setter Property="Background" Value="{DynamicResource CardBgBrush}"/>
                <Setter Property="BorderBrush" Value="{DynamicResource CardBorderBrush}"/>
                <Setter Property="BorderThickness" Value="1"/>
                <Setter Property="CornerRadius" Value="8"/>
                <Setter Property="Padding" Value="18"/>
            </Style>

            <Style TargetType="DataGrid">
                <Setter Property="Background" Value="Transparent"/>
                <Setter Property="Foreground" Value="{DynamicResource TextPrimaryBrush}"/>
                <Setter Property="BorderThickness" Value="0"/>
                <Setter Property="RowBackground" Value="Transparent"/>
                <Setter Property="AlternatingRowBackground" Value="#0C888888"/>
                <Setter Property="HorizontalGridLinesBrush" Value="#24888888"/>
                <Setter Property="GridLinesVisibility" Value="Horizontal"/>
                <Setter Property="HeadersVisibility" Value="Column"/>
                <Setter Property="AutoGenerateColumns" Value="False"/>
                <Setter Property="IsReadOnly" Value="True"/>
                <Setter Property="CanUserAddRows" Value="False"/>
                <Setter Property="CanUserResizeRows" Value="False"/>
                <Setter Property="SelectionMode" Value="Single"/>
                <Setter Property="FontSize" Value="12.5"/>
            </Style>

            <Style TargetType="DataGridColumnHeader">
                <Setter Property="Background" Value="{DynamicResource CardAltBrush}"/>
                <Setter Property="Foreground" Value="{DynamicResource TextMutedBrush}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
                <Setter Property="FontSize" Value="11.5"/>
                <Setter Property="Padding" Value="12,9"/>
                <Setter Property="BorderBrush" Value="{DynamicResource DividerBrush}"/>
                <Setter Property="BorderThickness" Value="0,0,0,1"/>
            </Style>

            <Style TargetType="DataGridCell">
                <Setter Property="Padding" Value="12,8"/>
                <Setter Property="BorderThickness" Value="0"/>
                <Setter Property="Template">
                    <Setter.Value>
                        <ControlTemplate TargetType="DataGridCell">
                            <Border Padding="{TemplateBinding Padding}" Background="Transparent">
                                <ContentPresenter VerticalAlignment="Center"/>
                            </Border>
                        </ControlTemplate>
                    </Setter.Value>
                </Setter>
            </Style>
        </ResourceDictionary>
    </Window.Resources>

    <Border x:Name="RootBorder" BorderBrush="{DynamicResource CardBorderBrush}" BorderThickness="1" Background="{DynamicResource AppBgBrush}">
        <Grid>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="244"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <!-- LEFT FLUENT NAVIGATION SIDEBAR -->
            <Border Grid.Column="0" Background="{DynamicResource SidebarBgBrush}" BorderBrush="{DynamicResource DividerBrush}" BorderThickness="0,0,1,0">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <StackPanel Grid.Row="0" Margin="18,16,16,18">
                        <StackPanel Orientation="Horizontal">
                            <Border Width="32" Height="32" CornerRadius="8" Background="{DynamicResource AccentFillBrush}">
                                <TextBlock Text="&#xE9D9;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16"
                                           Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <StackPanel Margin="10,0,0,0" VerticalAlignment="Center">
                                <TextBlock Text="System Health" FontSize="14.5" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimaryBrush}"/>
                                <TextBlock x:Name="TxtSidebarOs" Text="Windows Suite" FontSize="11" Foreground="{DynamicResource TextMutedBrush}" TextTrimming="CharacterEllipsis" MaxWidth="162"/>
                            </StackPanel>
                        </StackPanel>
                    </StackPanel>

                    <StackPanel Grid.Row="1">
                        <RadioButton x:Name="NavOverview" GroupName="Nav" Style="{StaticResource NavButtonStyle}" IsChecked="True">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE80F;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBlock Text="Overview" VerticalAlignment="Center"/>
                            </StackPanel>
                        </RadioButton>
                        <RadioButton x:Name="NavCompute" GroupName="Nav" Style="{StaticResource NavButtonStyle}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE950;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBlock Text="Compute &amp; Load" VerticalAlignment="Center"/>
                            </StackPanel>
                        </RadioButton>
                        <RadioButton x:Name="NavStorage" GroupName="Nav" Style="{StaticResource NavButtonStyle}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xEDA2;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBlock Text="Storage &amp; SMART" VerticalAlignment="Center"/>
                            </StackPanel>
                        </RadioButton>
                        <RadioButton x:Name="NavSecurity" GroupName="Nav" Style="{StaticResource NavButtonStyle}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE72E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBlock Text="Security Matrix" VerticalAlignment="Center"/>
                            </StackPanel>
                        </RadioButton>
                        <RadioButton x:Name="NavStability" GroupName="Nav" Style="{StaticResource NavButtonStyle}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE9D9;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBlock Text="Stability &amp; Events" VerticalAlignment="Center"/>
                            </StackPanel>
                        </RadioButton>
                        <RadioButton x:Name="NavMaint" GroupName="Nav" Style="{StaticResource NavButtonStyle}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE74D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" VerticalAlignment="Center" Margin="0,0,12,0"/>
                                <TextBlock Text="Maintenance" VerticalAlignment="Center"/>
                            </StackPanel>
                        </RadioButton>
                    </StackPanel>

                    <StackPanel Grid.Row="2" Margin="12,8,12,16">
                        <Button x:Name="BtnTheme" Style="{StaticResource FluentBtnStyle}" Margin="0,0,0,8" HorizontalContentAlignment="Left">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock x:Name="ThemeIcon" Text="&#xE706;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" VerticalAlignment="Center" Margin="0,0,10,0"/>
                                <TextBlock x:Name="ThemeLabel" Text="Switch to Light Mode" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                        <Button x:Name="BtnCopy" Style="{StaticResource FluentBtnStyle}" Margin="0,0,0,8" HorizontalContentAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE8C8;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                <TextBlock Text="Copy Summary" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                        <Button x:Name="BtnAudit" Style="{StaticResource FluentBtnStyle}" Margin="0,0,0,8" HorizontalContentAlignment="Center">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE72C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                <TextBlock Text="Re-Run Audit (Read-Only)" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                        <Button x:Name="BtnClean" Style="{StaticResource AccentBtnStyle}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE74D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                <TextBlock Text="Clean &amp; Optimize" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- RIGHT MAIN WORKSPACE -->
            <Grid Grid.Column="1">
                <Grid.RowDefinitions>
                    <RowDefinition Height="46"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <Grid Grid.Row="0">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="24,0,0,0">
                        <TextBlock x:Name="TxtPageTitle" Text="System Overview" FontSize="14" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimaryBrush}"/>
                        <TextBlock x:Name="TxtHeaderSub" Text="Initializing telemetry..." FontSize="12" Foreground="{DynamicResource TextMutedBrush}" Margin="14,1,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
                        <Button x:Name="BtnMin" Style="{StaticResource CaptionBtnStyle}" Content="&#xE921;"/>
                        <Button x:Name="BtnMax" Style="{StaticResource CaptionBtnStyle}">
                            <TextBlock x:Name="MaxIcon" Text="&#xE922;"/>
                        </Button>
                        <Button x:Name="BtnClose" Style="{StaticResource CloseBtnStyle}" Content="&#xE8BB;"/>
                    </StackPanel>
                </Grid>

                <Border x:Name="ToastBanner" Grid.Row="1" Panel.ZIndex="99" VerticalAlignment="Top" HorizontalAlignment="Right"
                        Margin="0,8,24,0" Padding="14,8" CornerRadius="6" Background="{DynamicResource InfoBgBrush}"
                        BorderBrush="{DynamicResource AccentBrush}" BorderThickness="1" Visibility="Collapsed">
                    <TextBlock x:Name="ToastText" Text="Copied to clipboard" FontSize="12.5" Foreground="{DynamicResource InfoFgBrush}" FontWeight="SemiBold"/>
                </Border>

                <!-- LOADING OVERLAY -->
                <Grid x:Name="LoadingOverlay" Grid.Row="1" Panel.ZIndex="50" Background="{DynamicResource AppBgBrush}">
                    <Border Style="{StaticResource CardStyle}" Width="500" VerticalAlignment="Center" HorizontalAlignment="Center" Padding="28">
                        <StackPanel>
                            <StackPanel Orientation="Horizontal" Margin="0,0,0,14">
                                <Border Width="40" Height="40" CornerRadius="20" Background="{DynamicResource InfoBgBrush}">
                                    <TextBlock Text="&#xE9D9;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18"
                                               Foreground="{DynamicResource AccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                                <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
                                    <TextBlock x:Name="TxtLoadingTitle" Text="Auditing System Telemetry" FontSize="16" FontWeight="SemiBold"/>
                                    <TextBlock x:Name="LoadStepText" Text="Preparing diagnostic engine..." FontSize="12.5" Foreground="{DynamicResource TextMutedBrush}" Margin="0,2,0,0"/>
                                </StackPanel>
                            </StackPanel>
                            <Grid Height="8" Margin="0,6,0,8">
                                <Border CornerRadius="4" Background="{DynamicResource TrackBrush}"/>
                                <ProgressBar x:Name="LoadBar" Minimum="0" Maximum="100" Value="5" Height="8"
                                             Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
                            </Grid>
                            <Grid>
                                <TextBlock x:Name="TxtLoadingFoot" Text="Read-only system health &amp; security audit" FontSize="11.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                <TextBlock x:Name="LoadPctText" Text="5%" FontSize="11.5" FontWeight="SemiBold" Foreground="{DynamicResource AccentBrush}" HorizontalAlignment="Right"/>
                            </Grid>
                        </StackPanel>
                    </Border>
                </Grid>

                <!-- PAGE 1: OVERVIEW -->
                <ScrollViewer x:Name="PageOverview" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="24,8,24,24" Visibility="Collapsed">
                    <StackPanel>
                        <Grid Margin="0,0,0,16">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="340"/>
                                <ColumnDefinition Width="16"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>

                            <Border Grid.Column="0" Style="{StaticResource CardStyle}">
                                <StackPanel HorizontalAlignment="Center">
                                    <TextBlock Text="SYSTEM HEALTH SCORE" FontSize="11" FontWeight="SemiBold" Foreground="{DynamicResource TextMutedBrush}" HorizontalAlignment="Center" Margin="0,0,0,14"/>
                                    <Grid Width="136" Height="136" Margin="0,0,0,14">
                                        <Ellipse Width="136" Height="136" Stroke="{DynamicResource TrackBrush}" StrokeThickness="10"/>
                                        <Ellipse x:Name="ScoreArc" Width="136" Height="136" Stroke="{DynamicResource OkFgBrush}" StrokeThickness="10"
                                                 StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeDashArray="39.5, 50" RenderTransformOrigin="0.5,0.5">
                                            <Ellipse.RenderTransform>
                                                <RotateTransform Angle="-90"/>
                                            </Ellipse.RenderTransform>
                                        </Ellipse>
                                        <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                                            <TextBlock x:Name="TxtScoreVal" Text="100" FontSize="36" FontWeight="Bold" HorizontalAlignment="Center" LineHeight="38"/>
                                            <TextBlock Text="OUT OF 100" FontSize="10" Foreground="{DynamicResource TextMutedBrush}" HorizontalAlignment="Center"/>
                                        </StackPanel>
                                    </Grid>
                                    <Border x:Name="BadgeGrade" CornerRadius="12" Padding="14,4" Background="{DynamicResource OkBgBrush}" HorizontalAlignment="Center" Margin="0,0,0,8">
                                        <TextBlock x:Name="TxtGradeBadge" Text="GRADE S - OPTIMAL" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource OkFgBrush}"/>
                                    </Border>
                                    <TextBlock x:Name="TxtScoreSummary" Text="Baseline verified" FontSize="12" Foreground="{DynamicResource TextSecondaryBrush}" TextAlignment="Center" TextWrapping="Wrap"/>
                                </StackPanel>
                            </Border>

                            <Grid Grid.Column="2">
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="*"/>
                                    <RowDefinition Height="14"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="14"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>

                                <Border Grid.Row="0" Grid.Column="0" Style="{StaticResource CardStyle}">
                                    <StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                                            <TextBlock Text="&#xE950;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="{DynamicResource AccentBrush}" Margin="0,0,8,0"/>
                                            <TextBlock Text="CPU &amp; Memory" FontSize="12.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                        </StackPanel>
                                        <TextBlock x:Name="KpiCpuVal" Text="0% / 0%" FontSize="24" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                        <TextBlock x:Name="KpiCpuSub" Text="Loading..." FontSize="12" Foreground="{DynamicResource TextSecondaryBrush}" TextTrimming="CharacterEllipsis"/>
                                    </StackPanel>
                                </Border>

                                <Border Grid.Row="0" Grid.Column="2" Style="{StaticResource CardStyle}">
                                    <StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                                            <TextBlock Text="&#xEDA2;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="{DynamicResource AccentBrush}" Margin="0,0,8,0"/>
                                            <TextBlock Text="System Drive Free" FontSize="12.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                        </StackPanel>
                                        <TextBlock x:Name="KpiDiskVal" Text="0 GB" FontSize="24" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                        <TextBlock x:Name="KpiDiskSub" Text="Loading..." FontSize="12" Foreground="{DynamicResource TextSecondaryBrush}" TextTrimming="CharacterEllipsis"/>
                                    </StackPanel>
                                </Border>

                                <Border Grid.Row="2" Grid.Column="0" Style="{StaticResource CardStyle}">
                                    <StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                                            <TextBlock Text="&#xE72E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="{DynamicResource OkFgBrush}" Margin="0,0,8,0"/>
                                            <TextBlock Text="Security Posture" FontSize="12.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                        </StackPanel>
                                        <TextBlock x:Name="KpiSecVal" Text="0 / 12" FontSize="24" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                        <TextBlock x:Name="KpiSecSub" Text="Loading..." FontSize="12" Foreground="{DynamicResource TextSecondaryBrush}" TextTrimming="CharacterEllipsis"/>
                                    </StackPanel>
                                </Border>

                                <Border Grid.Row="2" Grid.Column="2" Style="{StaticResource CardStyle}">
                                    <StackPanel>
                                        <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                                            <TextBlock Text="&#xE74D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="{DynamicResource AccentBrush}" Margin="0,0,8,0"/>
                                            <TextBlock x:Name="KpiMaintTitle" Text="Reclaimable Space" FontSize="12.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                        </StackPanel>
                                        <TextBlock x:Name="KpiMaintVal" Text="0 MB" FontSize="24" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                        <TextBlock x:Name="KpiMaintSub" Text="Audit only" FontSize="12" Foreground="{DynamicResource TextSecondaryBrush}" TextTrimming="CharacterEllipsis"/>
                                    </StackPanel>
                                </Border>
                            </Grid>
                        </Grid>

                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="16"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>

                            <Border Grid.Column="0" Style="{StaticResource CardStyle}">
                                <StackPanel>
                                    <TextBlock Text="System &amp; Boot Identity" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,12"/>
                                    <StackPanel x:Name="SysInfoPanel"/>
                                </StackPanel>
                            </Border>

                            <Border Grid.Column="2" Style="{StaticResource CardStyle}">
                                <StackPanel>
                                    <TextBlock Text="Score Deductions &amp; Action Items" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,12"/>
                                    <StackPanel x:Name="DeductionsPanel"/>
                                </StackPanel>
                            </Border>
                        </Grid>
                    </StackPanel>
                </ScrollViewer>

                <!-- PAGE 2: COMPUTE & TOP PROCESSES -->
                <ScrollViewer x:Name="PageCompute" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="24,8,24,24" Visibility="Collapsed">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}" Margin="0,0,0,16">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="28"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Grid.Column="0">
                                    <TextBlock Text="Processor Utilization" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                    <TextBlock x:Name="TxtCpuName" Text="CPU" FontSize="12.5" Foreground="{DynamicResource TextSecondaryBrush}" Margin="0,0,0,2"/>
                                    <TextBlock x:Name="TxtCpuTopo" Text="Cores" FontSize="12" Foreground="{DynamicResource TextMutedBrush}" Margin="0,0,0,12"/>
                                    <Grid Margin="0,0,0,6">
                                        <TextBlock Text="Current Load" FontSize="12" Foreground="{DynamicResource TextMutedBrush}"/>
                                        <TextBlock x:Name="TxtCpuPct" Text="0%" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Right"/>
                                    </Grid>
                                    <ProgressBar x:Name="BarCpu" Height="8" Minimum="0" Maximum="100" Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource TrackBrush}" BorderThickness="0"/>
                                </StackPanel>
                                <StackPanel Grid.Column="2">
                                    <TextBlock Text="Memory &amp; Paging" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                    <TextBlock x:Name="TxtRamDetail" Text="0 GB / 0 GB" FontSize="12.5" Foreground="{DynamicResource TextSecondaryBrush}" Margin="0,0,0,2"/>
                                    <TextBlock x:Name="TxtPagefile" Text="Pagefile" FontSize="12" Foreground="{DynamicResource TextMutedBrush}" Margin="0,0,0,12"/>
                                    <Grid Margin="0,0,0,6">
                                        <TextBlock Text="Physical RAM Used" FontSize="12" Foreground="{DynamicResource TextMutedBrush}"/>
                                        <TextBlock x:Name="TxtRamPct" Text="0%" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Right"/>
                                    </Grid>
                                    <ProgressBar x:Name="BarRam" Height="8" Minimum="0" Maximum="100" Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource TrackBrush}" BorderThickness="0"/>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="16"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Border Grid.Column="0" Style="{StaticResource CardStyle}">
                                <StackPanel>
                                    <TextBlock Text="Top 5 Memory Consumers" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,12"/>
                                    <StackPanel x:Name="TopRamPanel"/>
                                </StackPanel>
                            </Border>
                            <Border Grid.Column="2" Style="{StaticResource CardStyle}">
                                <StackPanel>
                                    <TextBlock Text="Top 5 Cumulative CPU Time" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,12"/>
                                    <StackPanel x:Name="TopCpuPanel"/>
                                </StackPanel>
                            </Border>
                        </Grid>
                    </StackPanel>
                </ScrollViewer>

                <!-- PAGE 3: STORAGE & SMART -->
                <ScrollViewer x:Name="PageStorage" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="24,8,24,24" Visibility="Collapsed">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}" Margin="0,0,0,16">
                            <StackPanel>
                                <TextBlock Text="Logical Volumes &amp; Capacity" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,14"/>
                                <StackPanel x:Name="VolumesPanel"/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource CardStyle}" Margin="0,0,0,16">
                            <StackPanel>
                                <TextBlock Text="Physical Drives &amp; SMART Reliability Counters" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,14"/>
                                <StackPanel x:Name="PhysicalDisksPanel"/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource CardStyle}">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Grid.Column="0">
                                    <TextBlock Text="SSD TRIM Policy" FontSize="12" Foreground="{DynamicResource TextMutedBrush}"/>
                                    <TextBlock x:Name="TxtTrimStatus" Text="Enabled" FontSize="14" FontWeight="SemiBold" Margin="0,4,0,0"/>
                                </StackPanel>
                                <StackPanel Grid.Column="1">
                                    <TextBlock Text="Volume Shadow Copies (System Restore)" FontSize="12" Foreground="{DynamicResource TextMutedBrush}"/>
                                    <TextBlock x:Name="TxtVssStatus" Text="Checking..." FontSize="14" FontWeight="SemiBold" Margin="0,4,0,0"/>
                                </StackPanel>
                            </Grid>
                        </Border>
                    </StackPanel>
                </ScrollViewer>

                <!-- PAGE 4: SECURITY & NETWORK -->
                <ScrollViewer x:Name="PageSecurity" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="24,8,24,24" Visibility="Collapsed">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}" Margin="0,0,0,16">
                            <StackPanel>
                                <Grid Margin="0,0,0,14">
                                    <TextBlock Text="Platform, Firmware &amp; Endpoint Security Matrix" FontSize="14.5" FontWeight="SemiBold"/>
                                    <TextBlock x:Name="TxtSecSummary" Text="" FontSize="12.5" Foreground="{DynamicResource AccentBrush}" HorizontalAlignment="Right" FontWeight="SemiBold"/>
                                </Grid>
                                <UniformGrid x:Name="SecMatrixGrid" Columns="2"/>
                            </StackPanel>
                        </Border>
                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <TextBlock Text="Network Connectivity, Latency &amp; Windows Firewall" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,12"/>
                                <StackPanel x:Name="NetworkPanel"/>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>

                <!-- PAGE 5: STABILITY & EVENTS -->
                <ScrollViewer x:Name="PageStability" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="24,8,24,24" Visibility="Collapsed">
                    <StackPanel>
                        <UniformGrid Columns="4" Margin="0,0,0,16">
                            <Border Style="{StaticResource CardStyle}" Margin="0,0,8,0">
                                <StackPanel>
                                    <TextBlock Text="DISM CheckHealth" FontSize="11.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                    <TextBlock x:Name="TxtDismVal" Text="Healthy" FontSize="16" FontWeight="SemiBold" Margin="0,6,0,0"/>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource CardStyle}" Margin="4,0,4,0">
                                <StackPanel>
                                    <TextBlock Text="24h System Errors" FontSize="11.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                    <TextBlock x:Name="TxtSysErrVal" Text="0" FontSize="20" FontWeight="SemiBold" Margin="0,4,0,0"/>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource CardStyle}" Margin="4,0,4,0">
                                <StackPanel>
                                    <TextBlock Text="24h App Crashes" FontSize="11.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                    <TextBlock x:Name="TxtAppCrashVal" Text="0" FontSize="20" FontWeight="SemiBold" Margin="0,4,0,0"/>
                                </StackPanel>
                            </Border>
                            <Border Style="{StaticResource CardStyle}" Margin="8,0,0,0">
                                <StackPanel>
                                    <TextBlock Text="7d KP41 / WHEA HW" FontSize="11.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                    <TextBlock x:Name="TxtHwErrVal" Text="0 / 0" FontSize="20" FontWeight="SemiBold" Margin="0,4,0,0"/>
                                </StackPanel>
                            </Border>
                        </UniformGrid>

                        <Grid Margin="0,0,0,16">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="16"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Border Grid.Column="0" Style="{StaticResource CardStyle}">
                                <StackPanel>
                                    <TextBlock Text="Automatic Services Audit" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,10"/>
                                    <StackPanel x:Name="ServicesPanel"/>
                                </StackPanel>
                            </Border>
                            <Border Grid.Column="2" Style="{StaticResource CardStyle}">
                                <StackPanel>
                                    <TextBlock Text="Startup Programs Inventory" FontSize="14.5" FontWeight="SemiBold" Margin="0,0,0,10"/>
                                    <StackPanel x:Name="StartupPanel"/>
                                </StackPanel>
                            </Border>
                        </Grid>

                        <Border Style="{StaticResource CardStyle}">
                            <StackPanel>
                                <Grid Margin="0,0,0,12">
                                    <TextBlock Text="System Critical &amp; Error Events (Last 24 Hours)" FontSize="14.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="TxtEventSearch" Width="260" HorizontalAlignment="Right" Padding="10,6"
                                             Background="{DynamicResource CardAltBrush}" Foreground="{DynamicResource TextPrimaryBrush}"
                                             CaretBrush="{DynamicResource TextPrimaryBrush}"
                                             BorderBrush="{DynamicResource CardBorderBrush}" BorderThickness="1" ToolTip="Filter events by source, ID, or message"/>
                                </Grid>
                                <Border x:Name="EventsEmptyBanner" CornerRadius="6" Padding="12" Background="{DynamicResource OkBgBrush}" Visibility="Collapsed">
                                    <TextBlock Text="Zero Critical or Error events recorded in the System log over the last 24 hours." Foreground="{DynamicResource OkFgBrush}" FontSize="12.5"/>
                                </Border>
                                <DataGrid x:Name="EventsDataGrid" MaxHeight="290">
                                    <DataGrid.Columns>
                                        <DataGridTextColumn Header="Time" Binding="{Binding Time}" Width="145"/>
                                        <DataGridTextColumn Header="Event ID" Binding="{Binding Id}" Width="80"/>
                                        <DataGridTextColumn Header="Source" Binding="{Binding Source}" Width="190"/>
                                        <DataGridTextColumn Header="Message" Binding="{Binding Message}" Width="*"/>
                                    </DataGrid.Columns>
                                </DataGrid>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>

                <!-- PAGE 6: MAINTENANCE & CLEANUP -->
                <ScrollViewer x:Name="PageMaint" Grid.Row="1" VerticalScrollBarVisibility="Auto" Padding="24,8,24,24" Visibility="Collapsed">
                    <StackPanel>
                        <Border Style="{StaticResource CardStyle}" Margin="0,0,0,16">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <StackPanel Grid.Column="0">
                                    <TextBlock x:Name="TxtMaintBannerTitle" Text="Maintenance Preview (Read-Only Audit)" FontSize="15" FontWeight="SemiBold"/>
                                    <TextBlock Text="Temporary caches, storage optimization, and threat signature updates." FontSize="12.5" Foreground="{DynamicResource TextMutedBrush}" Margin="0,4,0,0"/>
                                </StackPanel>
                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                    <StackPanel Margin="0,0,24,0">
                                        <TextBlock x:Name="TxtMaintSpaceLabel" Text="EST. RECLAIMABLE" FontSize="10.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                        <TextBlock x:Name="TxtReclaimedTotal" Text="0 MB" FontSize="20" FontWeight="Bold" Foreground="{DynamicResource OkFgBrush}"/>
                                    </StackPanel>
                                    <StackPanel>
                                        <TextBlock Text="CURRENT C: FREE" FontSize="10.5" Foreground="{DynamicResource TextMutedBrush}"/>
                                        <TextBlock x:Name="TxtFreeAfter" Text="0 GB" FontSize="20" FontWeight="Bold" Foreground="{DynamicResource AccentBrush}"/>
                                    </StackPanel>
                                </StackPanel>
                            </Grid>
                        </Border>

                        <Border Style="{StaticResource CardStyle}">
                            <DataGrid x:Name="MaintDataGrid">
                                <DataGrid.Columns>
                                    <DataGridTextColumn Header="Maintenance Task" Binding="{Binding Task}" Width="210"/>
                                    <DataGridTextColumn Header="Details" Binding="{Binding Detail}" Width="*"/>
                                    <DataGridTextColumn Header="Size / Freed" Binding="{Binding Freed}" Width="110"/>
                                    <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="105"/>
                                </DataGrid.Columns>
                            </DataGrid>
                        </Border>
                    </StackPanel>
                </ScrollViewer>
            </Grid>
        </Grid>
    </Border>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

$ctrl = @{}
$nsm = New-Object System.Xml.XmlNamespaceManager($xaml.NameTable)
$nsm.AddNamespace("x", "http://schemas.microsoft.com/winfx/2006/xaml")
$xaml.SelectNodes("//*[@x:Name]", $nsm) | ForEach-Object {
    $n = $_.GetAttribute("Name", "http://schemas.microsoft.com/winfx/2006/xaml")
    $ctrl[$n] = $window.FindName($n)
}

$script:UiErrShown = $false
$window.Dispatcher.Add_UnhandledException({
    param($s, $e)
    $e.Handled = $true
    if (-not $script:UiErrShown) {
        $script:UiErrShown = $true
        [System.Windows.MessageBox]::Show("UI Exception: $($e.Exception.Message)", "System Health", "OK", "Warning") | Out-Null
    }
})

# Apply detected OS & PowerShell version to UI Chrome immediately
$window.Title                 = "$osDisplayName System Health & Maintenance"
$ctrl['TxtSidebarOs'].Text    = "$osDisplayName $([char]0x2022) $psVerTag"
$ctrl['TxtLoadingTitle'].Text = "Auditing $osDisplayName Telemetry"
$ctrl['TxtHeaderSub'].Text    = "$($env:COMPUTERNAME)  |  $osDisplayName (Build $osBuildNum)  |  Scanning..."

# =======================================================================
# ATOMIC MERGED-DICTIONARY THEME SWITCHER (AUTO-DETECTED AT LAUNCH)
# =======================================================================
$script:IsDarkTheme = $initialDark

function Set-Theme {
    param([bool]$Dark)
    try {
        $script:IsDarkTheme = $Dark
        $md = $window.Resources.MergedDictionaries
        if ($Dark) {
            $md.Add($script:DarkDict)
            while ($md.Count -gt 1) { $md.RemoveAt(0) }
            $ctrl['ThemeIcon'].Text  = [string][char]0xE706
            $ctrl['ThemeLabel'].Text = 'Switch to Light Mode'
        } else {
            $md.Add($script:LightDict)
            while ($md.Count -gt 1) { $md.RemoveAt(0) }
            $ctrl['ThemeIcon'].Text  = [string][char]0xE708
            $ctrl['ThemeLabel'].Text = 'Switch to Dark Mode'
        }

        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
        if ($hwnd -ne [IntPtr]::Zero) { [WinDwmNative]::ApplyWinChrome($hwnd, $Dark, $osBuildNum) }
    } catch {
        [System.Windows.MessageBox]::Show("Theme switch error: $_", "System Health", "OK", "Warning") | Out-Null
    }
}

# Apply Windows theme automatically before showing window
Set-Theme $initialDark

$window.Add_SourceInitialized({
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    [WinDwmNative]::ApplyWinChrome($hwnd, $script:IsDarkTheme, $osBuildNum)
    try { [WinDwmNative]::SetConsoleVisible($false) } catch {}
})

$window.Add_StateChanged({
    if ($window.WindowState -eq 'Maximized') {
        $ctrl['RootBorder'].Margin = New-Object System.Windows.Thickness(7)
        $ctrl['MaxIcon'].Text = [string][char]0xE923
    } else {
        $ctrl['RootBorder'].Margin = New-Object System.Windows.Thickness(0)
        $ctrl['MaxIcon'].Text = [string][char]0xE922
    }
})

$ctrl['BtnMin'].Add_Click({ $window.WindowState = 'Minimized' })
$ctrl['BtnMax'].Add_Click({
    $window.WindowState = if ($window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }
})
$ctrl['BtnClose'].Add_Click({ $window.Close() })
$ctrl['BtnTheme'].Add_Click({ Set-Theme (-not $script:IsDarkTheme) })

function Show-Page {
    param([string]$PageKey, [string]$TitleText)
    foreach ($p in @('PageOverview','PageCompute','PageStorage','PageSecurity','PageStability','PageMaint')) {
        $ctrl[$p].Visibility = if ($p -eq $PageKey) { 'Visible' } else { 'Collapsed' }
    }
    $ctrl['TxtPageTitle'].Text = $TitleText
}

$ctrl['NavOverview'].Add_Checked({  Show-Page 'PageOverview'  'System Overview' })
$ctrl['NavCompute'].Add_Checked({   Show-Page 'PageCompute'   'Compute, Memory & Top Processes' })
$ctrl['NavStorage'].Add_Checked({   Show-Page 'PageStorage'   'Storage Volumes & SMART Health' })
$ctrl['NavSecurity'].Add_Checked({  Show-Page 'PageSecurity'  'Platform Security & Network' })
$ctrl['NavStability'].Add_Checked({ Show-Page 'PageStability' 'Stability, Services & Event Log' })
$ctrl['NavMaint'].Add_Checked({     Show-Page 'PageMaint'     'Weekly Maintenance & Safe Cleanup' })

$script:ToastTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ToastTimer.Interval = [TimeSpan]::FromSeconds(2.5)
$script:ToastTimer.Add_Tick({
    $ctrl['ToastBanner'].Visibility = 'Collapsed'
    $script:ToastTimer.Stop()
})
function Show-Toast([string]$Msg) {
    $ctrl['ToastText'].Text = $Msg
    $ctrl['ToastBanner'].Visibility = 'Visible'
    $script:ToastTimer.Stop(); $script:ToastTimer.Start()
}

# =======================================================================
# UI ELEMENT FACTORY HELPERS
# =======================================================================
function New-KVRow {
    param([string]$Key, [string]$Val)
    $g = New-Object System.Windows.Controls.Grid
    $g.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(145)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)

    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = $Key; $t1.FontSize = 12.5
    $t1.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextMutedBrush')
    [System.Windows.Controls.Grid]::SetColumn($t1, 0)

    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = $Val; $t2.FontSize = 12.5; $t2.TextWrapping = 'Wrap'
    $t2.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextPrimaryBrush')
    [System.Windows.Controls.Grid]::SetColumn($t2, 1)

    $g.Children.Add($t1) | Out-Null
    $g.Children.Add($t2) | Out-Null
    return $g
}

function New-Badge {
    param([string]$Text, [ValidateSet('Ok','Warn','Bad','Info')][string]$Kind)
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = New-Object System.Windows.CornerRadius(10)
    $b.Padding = New-Object System.Windows.Thickness(9, 2, 9, 2)
    $b.VerticalAlignment = 'Center'
    $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "${Kind}BgBrush")

    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = 11; $t.FontWeight = 'SemiBold'
    $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "${Kind}FgBrush")
    $b.Child = $t
    return $b
}

# =======================================================================
# BACKGROUND TELEMETRY & OPTIONAL SAFE MAINTENANCE WORKER (3.1 PIPELINE)
# =======================================================================
$script:Sync = [hashtable]::Synchronized(@{
    Pct    = 0
    Status = 'Initializing...'
    Done   = $false
    Error  = $null
    Data   = $null
})

$workerScript = {
    param($Sync, [bool]$RunCleanup = $false)
    $ErrorActionPreference = 'Continue'
    $ProgressPreference    = 'SilentlyContinue'

    function Format-Bytes {
        param([double]$Bytes)
        if ($Bytes -ge 1TB) { return "{0:N2} TB" -f ($Bytes / 1TB) }
        if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
        if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
        if ($Bytes -ge 1KB) { return "{0:N1} KB" -f ($Bytes / 1KB) }
        return "{0:N0} B" -f $Bytes
    }

    try {
        $swTotal  = [System.Diagnostics.Stopwatch]::StartNew()
        $sysDrive = $env:SystemDrive.TrimEnd(':')
        $degC     = "$([char]0x00B0)C"
        $score    = 100
        $deducts  = New-Object System.Collections.Generic.List[object]

        # 1. OS, Hardware & Reboot
        $Sync.Pct = 8; $Sync.Status = 'Auditing OS, hardware identity & pending reboot flags...'
        $os   = Get-CimInstance Win32_OperatingSystem
        $cs   = Get-CimInstance Win32_ComputerSystem
        $cpu  = @(Get-CimInstance Win32_Processor)
        $pCpu = $cpu | Select-Object -First 1

        $uptime     = (Get-Date) - $os.LastBootUpTime
        $osClean    = ($os.Caption -replace '^Microsoft\s+', '').Trim()
        $osText     = "$osClean (Build $($os.BuildNumber))"
        $hwModel    = "$($cs.Manufacturer) $($cs.Model)".Trim()
        $uptimeText = "$($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m"

        $rebootReasons = New-Object System.Collections.Generic.List[string]
        if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") { $rebootReasons.Add("CBS") }
        if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired") { $rebootReasons.Add("WinUpdate") }
        $uv = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Updates" -Name UpdateExeVolatile -ErrorAction SilentlyContinue).UpdateExeVolatile
        if ($null -ne $uv -and $uv -ne 0) { $rebootReasons.Add("Volatile") }
        $pendingReboot = $rebootReasons.Count -gt 0
        if ($pendingReboot) { $score -= 5; $deducts.Add([PSCustomObject]@{ Points = 5; Reason = "Pending Reboot ($($rebootReasons.ToArray() -join ', '))" }) }
        if ($uptime.TotalDays -gt 21) { $score -= 3; $deducts.Add([PSCustomObject]@{ Points = 3; Reason = "High Uptime ($([math]::Floor($uptime.TotalDays))d without reboot)" }) }

        $lastHotfix = Get-HotFix -ErrorAction SilentlyContinue | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
        $hotfixText = if ($lastHotfix) { "$($lastHotfix.HotFixID) ($($lastHotfix.InstalledOn.ToString('yyyy-MM-dd')))" } else { "Unavailable" }
        $powerScheme = try { $rs = (powercfg /getactivescheme 2>$null) -join ' '; if ($rs -match '\(([^)]+)\)') { $matches[1] } else { 'Default' } } catch { 'Default' }

        $batText = "N/A (Desktop / AC)"
        $batteries = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
        if ($batteries.Count -gt 0) {
            $bat = $batteries[0]
            $batText = "$($bat.EstimatedChargeRemaining)% Charge"
            try {
                $bs = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1
                $bf = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1
                if ($bs.DesignedCapacity -gt 0 -and $bf.FullChargedCapacity -gt 0) {
                    $bh = [math]::Round(($bf.FullChargedCapacity / $bs.DesignedCapacity) * 100, 1)
                    $batText = "$bh% Design Health ($($bat.EstimatedChargeRemaining)% Charge)"
                    if ($bh -lt 60) { $score -= 5; $deducts.Add([PSCustomObject]@{ Points = 5; Reason = "Battery Degraded ($bh%)" }) }
                }
            } catch {}
        }

        # 2. CPU, Memory & Top Processes
        $Sync.Pct = 20; $Sync.Status = 'Sampling CPU, memory, pagefile & top processes...'
        $cpuLoads = @($cpu | Where-Object { $null -ne $_.LoadPercentage } | ForEach-Object { $_.LoadPercentage })
        $cpuLoad  = if ($cpuLoads.Count -gt 0) { [math]::Round(($cpuLoads | Measure-Object -Average).Average, 1) } else { 0 }
        $cpuCores = ($cpu | Measure-Object NumberOfCores -Sum).Sum
        $cpuLogi  = ($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum

        $totalMem   = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
        $freeMem    = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $usedMem    = [math]::Round($totalMem - $freeMem, 2)
        $usedMemPct = if ($totalMem -gt 0) { [math]::Round(($usedMem / $totalMem) * 100, 1) } else { 0 }

        $pageFiles = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
        $pageText  = if ($pageFiles.Count -gt 0) {
            $pfU = ($pageFiles | Measure-Object CurrentUsage -Sum).Sum
            $pfM = ($pageFiles | Measure-Object AllocatedBaseSize -Sum).Sum
            "Pagefile: $([math]::Round($pfU / 1024, 2)) / $([math]::Round($pfM / 1024, 2)) GB"
        } else { "Pagefile: System Managed" }

        if ($cpuLoad -gt 85) { $score -= 8; $deducts.Add([PSCustomObject]@{ Points = 8; Reason = "High CPU Load ($cpuLoad%)" }) }
        if ($usedMemPct -gt 90) { $score -= 10; $deducts.Add([PSCustomObject]@{ Points = 10; Reason = "Critical RAM Usage ($usedMemPct%)" }) }
        elseif ($usedMemPct -gt 82) { $score -= 4; $deducts.Add([PSCustomObject]@{ Points = 4; Reason = "High RAM Usage ($usedMemPct%)" }) }

        $procs  = @(Get-Process -ErrorAction SilentlyContinue)
        $topRam = @($procs | Sort-Object WorkingSet64 -Descending | Select-Object -First 5 | ForEach-Object {
            [PSCustomObject]@{ Name = $_.ProcessName; MB = [math]::Round($_.WorkingSet64 / 1MB, 0); Raw = $_.WorkingSet64 }
        })
        $topCpu = @($procs | Where-Object { $null -ne $_.CPU } | Sort-Object CPU -Descending | Select-Object -First 5 | ForEach-Object {
            [PSCustomObject]@{ Name = $_.ProcessName; Sec = [math]::Round($_.CPU, 1) }
        })

        # 3. Storage & SMART
        $Sync.Pct = 32; $Sync.Status = 'Inspecting storage volumes, SMART & shadow copies...'
        $logicalDisks = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3")
        $physDisks    = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
        $shadowCopies = @(Get-CimInstance Win32_ShadowCopy -ErrorAction SilentlyContinue)

        $trimStatus = try {
            $to = (fsutil behavior query DisableDeleteNotify 2>$null) -join ' '
            if ($to -match 'DisableDeleteNotify\s*=\s*0') { 'Enabled (Active)' } else { 'Check Manual' }
        } catch { 'Unknown' }

        $volumes = @(foreach ($d in $logicalDisks) {
            if (-not $d.Size -or $d.Size -le 0) { continue }
            $sizeGB  = [math]::Round($d.Size / 1GB, 1)
            $freeGB  = [math]::Round($d.FreeSpace / 1GB, 1)
            $freePct = [math]::Round(($d.FreeSpace / $d.Size) * 100, 1)
            $usedPct = [math]::Round(100 - $freePct, 1)
            if ($freePct -lt 10)     { $score -= 15; $deducts.Add([PSCustomObject]@{ Points = 15; Reason = "Critical Disk Space on $($d.DeviceID) ($freePct% free)" }) }
            elseif ($freePct -lt 15) { $score -= 8;  $deducts.Add([PSCustomObject]@{ Points = 8;  Reason = "Low Disk Space on $($d.DeviceID) ($freePct% free)" }) }
            [PSCustomObject]@{ ID = $d.DeviceID; Label = $d.VolumeName; FS = $d.FileSystem; SizeGB = $sizeGB; FreeGB = $freeGB; FreePct = $freePct; UsedPct = $usedPct }
        })

        $phys = @(foreach ($pd in $physDisks) {
            $ok = $pd.HealthStatus -eq 'Healthy'
            if (-not $ok) { $score -= 25; $deducts.Add([PSCustomObject]@{ Points = 25; Reason = "Unhealthy Disk: $($pd.FriendlyName)" }) }
            $rel = $pd | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
            $meta = New-Object System.Collections.Generic.List[string]
            if ($rel) {
                if ($null -ne $rel.Wear) {
                    $meta.Add("Wear: $($rel.Wear)%")
                    if ($rel.Wear -ge 80) { $score -= 10; $deducts.Add([PSCustomObject]@{ Points = 10; Reason = "High SSD Wear ($($pd.FriendlyName): $($rel.Wear)%)" }) }
                }
                if ($null -ne $rel.Temperature -and $rel.Temperature -gt 0) {
                    $meta.Add("Temp: $($rel.Temperature)$degC")
                    if ($rel.Temperature -ge 65) { $score -= 8; $deducts.Add([PSCustomObject]@{ Points = 8; Reason = "High Disk Temp ($($pd.FriendlyName): $($rel.Temperature)$degC)" }) }
                }
                if ($null -ne $rel.PowerOnHours -and $rel.PowerOnHours -gt 0) { $meta.Add("Power-On: $($rel.PowerOnHours)h") }
            }
            [PSCustomObject]@{
                Name = $pd.FriendlyName; Media = $pd.MediaType; Bus = $pd.BusType
                SizeGB = [math]::Round($pd.Size / 1GB, 0); Health = $pd.HealthStatus; IsHealthy = $ok
                Telemetry = if ($meta.Count -gt 0) { $meta.ToArray() -join '  |  ' } else { 'SMART counters not exposed' }
            }
        })

        $vssText = if ($shadowCopies.Count -gt 0) {
            $lv = ($shadowCopies | Where-Object { $_.InstallDate } | Sort-Object InstallDate -Descending | Select-Object -First 1).InstallDate
            if ($lv) { "$($shadowCopies.Count) restore point(s) (Latest: $($lv.ToString('yyyy-MM-dd HH:mm')))" } else { "$($shadowCopies.Count) restore point(s)" }
        } else { "None (System Restore disabled or empty)" }

        # 4. Services & Network
        $Sync.Pct = 44; $Sync.Status = 'Auditing Automatic services, network latency & firewall...'
        $allAuto   = @(Get-CimInstance Win32_Service -Filter "StartMode='Auto'" -ErrorAction SilentlyContinue)
        $stopped   = @($allAuto | Where-Object { $_.State -ne 'Running' })
        $failedSvc = @($stopped | Where-Object { -not $_.DelayedAutoStart -and $_.ExitCode -ne 0 -and $_.ExitCode -ne 1077 })
        $trigSvc   = @($stopped | Where-Object { $_.DelayedAutoStart -or $_.ExitCode -eq 0 -or $_.ExitCode -eq 1077 })
        foreach ($fs in $failedSvc) { $score -= 5; $deducts.Add([PSCustomObject]@{ Points = 5; Reason = "Failed Auto Service: $($fs.Name) (Exit $($fs.ExitCode))" }) }

        $nic = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.HardwareInterface } | Select-Object -First 1
        $ip4 = if ($nic) { (Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1).IPAddress } else { 'N/A' }
        $gw  = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop

        $pingOK = $false; $extMs = $null
        try {
            $pinger = New-Object System.Net.NetworkInformation.Ping
            $reply  = $pinger.Send('1.1.1.1', 2000)
            if ($reply -and $reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                $pingOK = $true
                $extMs  = $reply.RoundtripTime
            }
            $pinger.Dispose()
        } catch {}

        $dnsSw = [System.Diagnostics.Stopwatch]::StartNew()
        $dnsOK = try { [System.Net.Dns]::GetHostAddresses("microsoft.com") | Out-Null; $true } catch { $false }
        $dnsSw.Stop()
        $dnsMs = [math]::Round($dnsSw.Elapsed.TotalMilliseconds, 0)
        if (-not $pingOK -or -not $dnsOK) { $score -= 12; $deducts.Add([PSCustomObject]@{ Points = 12; Reason = "Network / DNS Connectivity Failure" }) }

        $fwProfiles = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)
        $fwDisabled = @($fwProfiles | Where-Object { -not $_.Enabled })
        if ($fwDisabled.Count -gt 0) { $score -= 10; $deducts.Add([PSCustomObject]@{ Points = 10; Reason = "Firewall Disabled ($($fwDisabled.Name -join ', '))" }) }

        # 5. Security Matrix
        $Sync.Pct = 58; $Sync.Status = 'Evaluating TPM, Secure Boot, VBS, HVCI & Defender...'
        $dg     = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue
        $lsa    = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -ErrorAction SilentlyContinue
        $cgScen = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\CredentialGuard' -ErrorAction SilentlyContinue).Enabled
        $svcRun = if ($dg) { @($dg.SecurityServicesRunning) } else { @() }
        $evBoot = @(Get-WinEvent -FilterHashtable @{ LogName='System'; ProviderName='Microsoft-Windows-Wininit'; Id=12,13; StartTime=$os.LastBootUpTime } -ErrorAction SilentlyContinue)
        $evIds  = @($evBoot | ForEach-Object { $_.Id })

        $vbsOn  = ($dg -and $dg.VirtualizationBasedSecurityStatus -eq 2)
        $hvciOn = (2 -in $svcRun)
        $khspOn = (5 -in $svcRun)
        $cgOn   = (1 -in $svcRun) -or (($evIds -contains 13) -and [bool](Get-Process -Name 'LsaIso' -ErrorAction SilentlyContinue) -and ($lsa.LsaCfgFlags -in 1, 2 -or $cgScen -eq 1))
        $pplOn  = ($evIds -contains 12) -or ($lsa.RunAsPPL -in 1, 2)
        $bl     = try { Get-BitLockerVolume -MountPoint "${sysDrive}:" -ErrorAction Stop } catch { $null }
        $blOn   = ($bl -and $bl.ProtectionStatus -eq 'On' -and $bl.VolumeStatus -eq 'FullyEncrypted')
        $tpm    = try { Get-Tpm -ErrorAction Stop } catch { $null }
        $tpmOn  = ($tpm -and $tpm.TpmPresent -and $tpm.TpmReady)
        $sb     = try { Confirm-SecureBootUEFI -ErrorAction Stop } catch { $null }
        $sbOn   = ($sb -eq $true)
        $mpSt   = try { Get-MpComputerStatus -ErrorAction Stop } catch { $null }
        $mpPr   = try { Get-MpPreference -ErrorAction Stop } catch { $null }
        $rtpOn  = ($mpSt -and $mpSt.RealTimeProtectionEnabled)
        $tampOn = ($mpSt -and $mpSt.IsTamperProtected)
        $cfaVal = if ($mpPr) { $mpPr.EnableControlledFolderAccess } else { 0 }
        $uacOn  = ((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name EnableLUA -ErrorAction SilentlyContinue).EnableLUA -eq 1)
        $rdpOff = ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -ErrorAction SilentlyContinue).fDenyTSConnections -eq 1)

        if (-not $rtpOn)  { $score -= 20; $deducts.Add([PSCustomObject]@{ Points = 20; Reason = "Defender Real-Time Protection Off" }) }
        if (-not $sbOn)   { $score -= 5;  $deducts.Add([PSCustomObject]@{ Points = 5;  Reason = "Secure Boot Disabled / Legacy" }) }
        if (-not $tpmOn)  { $score -= 5;  $deducts.Add([PSCustomObject]@{ Points = 5;  Reason = "TPM 2.0 Not Ready" }) }
        if (-not $blOn)   { $score -= 5;  $deducts.Add([PSCustomObject]@{ Points = 5;  Reason = "BitLocker Not Active on ${sysDrive}:" }) }
        if (-not $vbsOn)  { $score -= 3;  $deducts.Add([PSCustomObject]@{ Points = 3;  Reason = "VBS Engine Off" }) }
        if (-not $hvciOn) { $score -= 3;  $deducts.Add([PSCustomObject]@{ Points = 3;  Reason = "Memory Integrity (HVCI) Off" }) }
        if (-not $pplOn)  { $score -= 3;  $deducts.Add([PSCustomObject]@{ Points = 3;  Reason = "LSA Protection (RunAsPPL) Off" }) }

        $secItems = @(
            [PSCustomObject]@{ Label = 'TPM 2.0 Module';          Active = $tpmOn;  WarnOnly = $false; Detail = if($tpmOn){'Present & Ready'}else{'Not Ready'} }
            [PSCustomObject]@{ Label = 'Secure Boot (UEFI)';      Active = $sbOn;   WarnOnly = $false; Detail = if($sbOn){'Enabled'}else{'Disabled / Legacy'} }
            [PSCustomObject]@{ Label = 'Defender Real-Time';      Active = $rtpOn;  WarnOnly = $false; Detail = if($rtpOn){'Active'}else{'OFF'} }
            [PSCustomObject]@{ Label = 'Tamper Protection';       Active = $tampOn; WarnOnly = $true;  Detail = if($tampOn){'Protected'}else{'Off'} }
            [PSCustomObject]@{ Label = 'VBS Engine (VTL1)';       Active = $vbsOn;  WarnOnly = $false; Detail = if($vbsOn){'Running'}else{'Off'} }
            [PSCustomObject]@{ Label = 'Memory Integrity (HVCI)'; Active = $hvciOn; WarnOnly = $false; Detail = if($hvciOn){'Active'}else{'Off'} }
            [PSCustomObject]@{ Label = 'Kernel Stack Protection'; Active = $khspOn; WarnOnly = $true;  Detail = if($khspOn){'Active (KHSP)'}else{'Off'} }
            [PSCustomObject]@{ Label = 'Credential Guard';        Active = $cgOn;   WarnOnly = $true;  Detail = if($cgOn){'Active (LsaIso)'}else{'Off'} }
            [PSCustomObject]@{ Label = 'LSA Protection (PPL)';    Active = $pplOn;  WarnOnly = $false; Detail = if($pplOn){'RunAsPPL Active'}else{'Off'} }
            [PSCustomObject]@{ Label = "BitLocker (${sysDrive}:)";Active = $blOn;   WarnOnly = $true;  Detail = if($blOn){'Fully Encrypted'}elseif($bl){"$($bl.ProtectionStatus)"}else{'Unavailable'} }
            [PSCustomObject]@{ Label = 'Controlled Folder Access';Active = ($cfaVal -eq 1); WarnOnly = $true; Detail = switch($cfaVal){1{'Enabled'}2{'Audit Mode'}default{'Disabled'}} }
            [PSCustomObject]@{ Label = 'UAC & RDP Posture';       Active = ($uacOn -and $rdpOff); WarnOnly = $true; Detail = "UAC:$(if($uacOn){'On'}else{'Off'}) | RDP:$(if($rdpOff){'Disabled'}else{'Enabled'})" }
        )

        # 6. Stability, DISM & Startup
        $Sync.Pct = 70; $Sync.Status = 'Scanning event logs & running DISM /CheckHealth...'
        $cut24h = (Get-Date).AddHours(-24)
        $cut7d  = (Get-Date).AddDays(-7)
        $sysErr = @(Get-WinEvent -FilterHashtable @{ LogName='System'; Level=1,2; StartTime=$cut24h } -ErrorAction SilentlyContinue)
        $appErr = @(Get-WinEvent -FilterHashtable @{ LogName='Application'; ProviderName='Application Error','Windows Error Reporting'; Id=1000,1001; StartTime=$cut24h } -ErrorAction SilentlyContinue)
        $kp41   = @(Get-WinEvent -FilterHashtable @{ LogName='System'; ProviderName='Microsoft-Windows-Kernel-Power'; Id=41; StartTime=$cut7d } -ErrorAction SilentlyContinue)
        $whea   = @(Get-WinEvent -FilterHashtable @{ LogName='System'; ProviderName='Microsoft-Windows-WHEA-Logger'; Level=1,2,3; StartTime=$cut7d } -ErrorAction SilentlyContinue)

        $dismRaw = (& dism.exe /Online /Cleanup-Image /CheckHealth 2>&1) -join ' '
        $dismOK  = ($LASTEXITCODE -eq 0) -and ($dismRaw -match 'No component store corruption detected')
        $dismTxt = if ($dismOK) { 'Healthy' } elseif ($dismRaw -match 'repairable') { 'Repairable' } else { "Flagged ($LASTEXITCODE)" }

        if (-not $dismOK)         { $score -= 20; $deducts.Add([PSCustomObject]@{ Points = 20; Reason = "DISM Component Store Flagged" }) }
        if ($whea.Count -gt 0)    { $score -= 15; $deducts.Add([PSCustomObject]@{ Points = 15; Reason = "$($whea.Count) WHEA Hardware Error(s) (7d)" }) }
        if ($kp41.Count -gt 0)    { $score -= 10; $deducts.Add([PSCustomObject]@{ Points = 10; Reason = "$($kp41.Count) Unexpected Shutdown(s) (7d)" }) }
        if ($sysErr.Count -gt 10) { $score -= 8;  $deducts.Add([PSCustomObject]@{ Points = 8;  Reason = "$($sysErr.Count) System Errors (24h)" }) }
        elseif ($sysErr.Count -gt 0) { $score -= 3; $deducts.Add([PSCustomObject]@{ Points = 3; Reason = "$($sysErr.Count) System Error(s) (24h)" }) }

        $startup = New-Object System.Collections.Generic.List[object]
        foreach ($rp in @(
            @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Scope = 'HKLM-64' },
            @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Scope = 'HKLM-32' },
            @{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Scope = 'HKCU' }
        )) {
            if (Test-Path $rp.Path) {
                (Get-ItemProperty $rp.Path -ErrorAction SilentlyContinue).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } | ForEach-Object {
                    $startup.Add([PSCustomObject]@{ Name = $_.Name; Scope = $rp.Scope })
                }
            }
        }

        # 7. Maintenance Preview (Audit-Only) OR Execute Safe Cleanup & Optimization
        $freeBefore = (Get-PSDrive -Name $sysDrive).Free
        $maint = New-Object System.Collections.Generic.List[object]
        $tCut = (Get-Date).AddDays(-7)

        if ($RunCleanup) {
            $Sync.Pct = 82; $Sync.Status = 'Running safe cleanup & drive optimization...'

            # Temp >7d
            $tCnt = 0; $tBytes = 0.0
            foreach ($fld in (@($env:TEMP, "$env:SystemRoot\Temp", "$env:LocalAppData\Temp") | Select-Object -Unique)) {
                if (Test-Path $fld) {
                    Get-ChildItem -Path $fld -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $tCut } | ForEach-Object {
                        $len = $_.Length; try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $tCnt++; $tBytes += $len } catch {}
                    }
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'Temp Directories (>7d)'; Detail = "Removed $tCnt stale temporary file(s)"; Freed = Format-Bytes $tBytes; Status = 'OK' })

            # UWP TempState >7d
            $uCnt = 0; $uBytes = 0.0
            if (Test-Path "$env:LocalAppData\Packages") {
                Get-ChildItem "$env:LocalAppData\Packages" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    @((Join-Path $_.FullName "TempState"), (Join-Path $_.FullName "AC\Temp")) | Where-Object { Test-Path $_ } | ForEach-Object {
                        Get-ChildItem -Path $_ -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $tCut } | ForEach-Object {
                            $len = $_.Length; try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $uCnt++; $uBytes += $len } catch {}
                        }
                    }
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'UWP App TempState (>7d)'; Detail = "Removed $uCnt stale Store app temp file(s)"; Freed = Format-Bytes $uBytes; Status = 'OK' })

            # Delivery Optimization
            if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
                try {
                    Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null
                    $maint.Add([PSCustomObject]@{ Task = 'Delivery Optimization'; Detail = 'Cleared peer delivery cache via native cmdlet'; Freed = 'Auto'; Status = 'OK' })
                } catch {
                    $maint.Add([PSCustomObject]@{ Task = 'Delivery Optimization'; Detail = 'Skipped (service unavailable or busy)'; Freed = '-'; Status = 'Skipped' })
                }
            } else {
                $maint.Add([PSCustomObject]@{ Task = 'Delivery Optimization'; Detail = 'Cmdlet unavailable on this Windows edition'; Freed = '-'; Status = 'Skipped' })
            }

            # Package Manager Caches
            $pBytes = 0.0
            foreach ($cp in @("$env:LocalAppData\UniGetUI\CachedData", "$env:LocalAppData\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\cache")) {
                if (Test-Path $cp) {
                    Get-ChildItem $cp -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
                        $len = $_.Length; try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $pBytes += $len } catch {}
                    }
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'UniGetUI & Winget Cache'; Detail = 'Pruned package manager download caches'; Freed = Format-Bytes $pBytes; Status = 'OK' })

            # Recycle Bin & DNS/ARP
            $rbBytes = 0.0
            try {
                $sh = New-Object -ComObject Shell.Application
                $rf = $sh.NameSpace(0xA)
                if ($rf) { foreach ($it in $rf.Items()) { $rbBytes += [double]$it.Size } }
            } catch {}
            Clear-RecycleBin -Force -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
            Clear-DnsClientCache -ErrorAction SilentlyContinue
            netsh interface ip delete arpcache | Out-Null
            $maint.Add([PSCustomObject]@{ Task = 'Recycle Bin & DNS/ARP'; Detail = 'Emptied Recycle Bin; flushed DNS & ARP caches'; Freed = Format-Bytes $rbBytes; Status = 'OK' })

            # Storage Optimization
            $optList = New-Object System.Collections.Generic.List[string]
            Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter } | ForEach-Object {
                $lt = $_.DriveLetter
                $pt = Get-Partition -DriveLetter $lt -ErrorAction SilentlyContinue
                $pd = if ($pt) { Get-PhysicalDisk -DeviceNumber $pt.DiskNumber -ErrorAction SilentlyContinue } else { $null }
                if ($pd -and $pd.MediaType -eq 'HDD') {
                    Optimize-Volume -DriveLetter $lt -Defrag -Verbose:$false -ErrorAction SilentlyContinue
                    $optList.Add("${lt}: Defrag")
                } else {
                    Optimize-Volume -DriveLetter $lt -ReTrim -Verbose:$false -ErrorAction SilentlyContinue
                    $optList.Add("${lt}: TRIM")
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'Fixed Drive Optimization'; Detail = ($optList.ToArray() -join ', '); Freed = 'Done'; Status = 'OK' })

            # Defender Signature Update
            $Sync.Pct = 92; $Sync.Status = 'Updating Windows Defender threat signatures...'
            $defSW = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                Update-MpSignature -ErrorAction Stop
                $defSW.Stop()
                $df = Get-MpComputerStatus -ErrorAction Stop
                $maint.Add([PSCustomObject]@{
                    Task   = 'Defender Signatures'
                    Detail = "Updated in $([math]::Round($defSW.Elapsed.TotalSeconds, 1))s (v$($df.AntivirusSignatureVersion), Scan $($df.QuickScanAge)d ago)"
                    Freed  = 'Fresh'
                    Status = 'OK'
                })
            } catch {
                $maint.Add([PSCustomObject]@{ Task = 'Defender Signatures'; Detail = "Update check warning: $_"; Freed = '-'; Status = 'Failed' })
            }

            $freeAfter = (Get-PSDrive -Name $sysDrive).Free
            $reclaimed = [math]::Max(0.0, ($freeAfter - $freeBefore))
        } else {
            # Read-only audit mode: measure reclaimable space without deleting/modifying anything
            $Sync.Pct = 84; $Sync.Status = 'Estimating reclaimable cache & Recycle Bin space (read-only)...'

            $tCnt = 0; $tBytes = 0.0
            foreach ($fld in (@($env:TEMP, "$env:SystemRoot\Temp", "$env:LocalAppData\Temp") | Select-Object -Unique)) {
                if (Test-Path $fld) {
                    Get-ChildItem -Path $fld -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $tCut } | ForEach-Object {
                        $tCnt++; $tBytes += $_.Length
                    }
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'Temp Directories (>7d)'; Detail = "$tCnt stale temporary file(s) eligible"; Freed = Format-Bytes $tBytes; Status = if ($tCnt -gt 0) { 'Ready' } else { 'Clean' } })

            $uCnt = 0; $uBytes = 0.0
            if (Test-Path "$env:LocalAppData\Packages") {
                Get-ChildItem "$env:LocalAppData\Packages" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    @((Join-Path $_.FullName "TempState"), (Join-Path $_.FullName "AC\Temp")) | Where-Object { Test-Path $_ } | ForEach-Object {
                        Get-ChildItem -Path $_ -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $tCut } | ForEach-Object {
                            $uCnt++; $uBytes += $_.Length
                        }
                    }
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'UWP App TempState (>7d)'; Detail = "$uCnt stale Store app temp file(s) eligible"; Freed = Format-Bytes $uBytes; Status = if ($uCnt -gt 0) { 'Ready' } else { 'Clean' } })

            $maint.Add([PSCustomObject]@{ Task = 'Delivery Optimization'; Detail = 'Untouched in read-only audit (run Clean to clear)'; Freed = '-'; Status = 'Ready' })

            $pBytes = 0.0
            foreach ($cp in @("$env:LocalAppData\UniGetUI\CachedData", "$env:LocalAppData\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\cache")) {
                if (Test-Path $cp) {
                    Get-ChildItem $cp -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $pBytes += $_.Length }
                }
            }
            $maint.Add([PSCustomObject]@{ Task = 'UniGetUI & Winget Cache'; Detail = 'Package manager download cache measured'; Freed = Format-Bytes $pBytes; Status = if ($pBytes -gt 0) { 'Ready' } else { 'Clean' } })

            $rbBytes = 0.0
            try {
                $sh = New-Object -ComObject Shell.Application
                $rf = $sh.NameSpace(0xA)
                if ($rf) { foreach ($it in $rf.Items()) { $rbBytes += [double]$it.Size } }
            } catch {}
            $maint.Add([PSCustomObject]@{ Task = 'Recycle Bin & DNS/ARP'; Detail = 'Recycle Bin measured (DNS/ARP untouched in audit)'; Freed = Format-Bytes $rbBytes; Status = if ($rbBytes -gt 0) { 'Ready' } else { 'Clean' } })

            $optPreview = New-Object System.Collections.Generic.List[string]
            Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter } | ForEach-Object {
                $lt = $_.DriveLetter
                $pt = Get-Partition -DriveLetter $lt -ErrorAction SilentlyContinue
                $pd = if ($pt) { Get-PhysicalDisk -DeviceNumber $pt.DiskNumber -ErrorAction SilentlyContinue } else { $null }
                if ($pd -and $pd.MediaType -eq 'HDD') { $optPreview.Add("${lt}: Defrag") } else { $optPreview.Add("${lt}: TRIM") }
            }
            $maint.Add([PSCustomObject]@{ Task = 'Fixed Drive Optimization'; Detail = "Pending: $($optPreview.ToArray() -join ', ')"; Freed = '-'; Status = 'Ready' })

            if ($mpSt) {
                $maint.Add([PSCustomObject]@{
                    Task   = 'Defender Signatures'
                    Detail = "Current v$($mpSt.AntivirusSignatureVersion) (Age: $($mpSt.AntivirusSignatureAge)d, Scan $($mpSt.QuickScanAge)d ago)"
                    Freed  = 'Checked'
                    Status = 'OK'
                })
            } else {
                $maint.Add([PSCustomObject]@{ Task = 'Defender Signatures'; Detail = 'Defender status unavailable'; Freed = '-'; Status = 'Skipped' })
            }

            $freeAfter = $freeBefore
            $reclaimed = $tBytes + $uBytes + $pBytes + $rbBytes
        }

        $swTotal.Stop()

        $score = [math]::Max(0, $score)
        $grade = switch ($score) {
            { $_ -ge 95 } { 'S'; break }
            { $_ -ge 85 } { 'A'; break }
            { $_ -ge 75 } { 'B'; break }
            { $_ -ge 60 } { 'C'; break }
            default       { 'D' }
        }

        $Sync.Data = [PSCustomObject]@{
            IsCleanupRun = $RunCleanup
            HostName     = $env:COMPUTERNAME
            Timestamp    = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
            RuntimeSec   = [math]::Round($swTotal.Elapsed.TotalSeconds, 1)
            Score        = $score
            Grade        = $grade
            Deductions   = $deducts.ToArray()
            OS           = $osText
            OSName       = $osClean
            HwModel      = $hwModel
            Uptime       = "$uptimeText (Boot $($os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm')))"
            RebootFlag   = if ($pendingReboot) { "Pending ($($rebootReasons.ToArray() -join ', '))" } else { "Clear" }
            PendingReb   = $pendingReboot
            LastHotfix   = $hotfixText
            PowerPlan    = $powerScheme
            Battery      = $batText
            CpuName      = ($pCpu.Name -replace '\(R\)|\(TM\)|CPU\s*', '').Trim()
            CpuTopo      = "$cpuCores Cores / $cpuLogi Logical Threads"
            CpuLoad      = $cpuLoad
            RamUsed      = $usedMem
            RamTotal     = $totalMem
            RamPct       = $usedMemPct
            Pagefile     = $pageText
            TopRam       = $topRam
            TopCpu       = $topCpu
            Volumes      = $volumes
            PhysDisks    = $phys
            TrimStatus   = $trimStatus
            VssStatus    = $vssText
            SecItems     = $secItems
            ActiveNic    = if ($nic) { "$($nic.Name) ($($nic.LinkSpeed))" } else { 'Disconnected' }
            IPv4         = $ip4
            Gateway      = if ($gw) { $gw } else { 'N/A' }
            ExtPing      = if ($pingOK) { "OK (${extMs} ms)" } else { 'FAILED' }
            PingOK       = $pingOK
            DnsStatus    = if ($dnsOK) { "OK (${dnsMs} ms)" } else { 'FAILED' }
            DnsOK        = $dnsOK
            FwProfiles   = $fwProfiles
            DismOK       = $dismOK
            DismTxt      = $dismTxt
            SysErrCount  = $sysErr.Count
            AppErrCount  = $appErr.Count
            Kp41Count    = $kp41.Count
            WheaCount    = $whea.Count
            FailedSvc    = $failedSvc
            TrigSvcCount = $trigSvc.Count
            StartupItems = $startup.ToArray()
            Events       = @($sysErr | Select-Object -First 40 | ForEach-Object {
                [PSCustomObject]@{
                    Time    = $_.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss')
                    Id      = $_.Id
                    Source  = $_.ProviderName
                    Message = ($_.Message -replace '[\r\n]+', ' ').Trim()
                }
            })
            MaintRows    = $maint.ToArray()
            ReclaimedStr = Format-Bytes $reclaimed
            FreeAfterStr = Format-Bytes $freeAfter
        }
        $Sync.Pct    = 100
        $Sync.Status = 'Complete'
        $Sync.Done   = $true
    } catch {
        $Sync.Error = "$_ (Line $($_.InvocationInfo.ScriptLineNumber))"
        $Sync.Done  = $true
    }
}

# =======================================================================
# POPULATE FLUENT UI FROM COLLECTED TELEMETRY
# =======================================================================
$script:LatestData = $null

function Render-Dashboard {
    param($d, [string]$TargetPage = 'PageOverview')
    $script:LatestData = $d

    $modeTag = if ($d.IsCleanupRun) { 'Audit + Clean' } else { 'Read-Only Audit' }
    $ctrl['TxtHeaderSub'].Text = "$($d.HostName)  |  $($d.OS)  |  $modeTag in $($d.RuntimeSec)s ($($d.Timestamp))"

    $dash = [math]::Round(($d.Score / 100.0) * 39.58, 2)
    $dc = New-Object System.Windows.Media.DoubleCollection
    $dc.Add([double]$dash); $dc.Add([double]50.0)
    $ctrl['ScoreArc'].StrokeDashArray = $dc
    $ctrl['TxtScoreVal'].Text = "$($d.Score)"

    $scoreKind = if ($d.Score -ge 85) { 'Ok' } elseif ($d.Score -ge 70) { 'Warn' } else { 'Bad' }
    $ctrl['ScoreArc'].SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, "${scoreKind}FgBrush")
    $ctrl['BadgeGrade'].SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "${scoreKind}BgBrush")
    $ctrl['TxtGradeBadge'].SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "${scoreKind}FgBrush")
    $gradeLabel = switch ($d.Grade) { 'S' {'OPTIMAL'} 'A' {'HEALTHY'} 'B' {'FAIR'} 'C' {'ATTENTION'} default {'CRITICAL'} }
    $ctrl['TxtGradeBadge'].Text = "GRADE $($d.Grade) $([char]0x2022) $gradeLabel"
    $ctrl['TxtScoreSummary'].Text = if ($d.Deductions.Count -eq 0) { "Zero deductions across hardware, security & stability." } else { "$($d.Deductions.Count) item(s) affected score." }

    $ctrl['KpiCpuVal'].Text = "$($d.CpuLoad)% / $($d.RamPct)%"
    $ctrl['KpiCpuSub'].Text = "RAM: $($d.RamUsed) GB / $($d.RamTotal) GB"

    $sysVol = $d.Volumes | Where-Object { $_.ID -eq "$($env:SystemDrive)" } | Select-Object -First 1
    if ($sysVol) {
        $ctrl['KpiDiskVal'].Text = "$($sysVol.FreeGB) GB"
        $ctrl['KpiDiskSub'].Text = "$($sysVol.FreePct)% free of $($sysVol.SizeGB) GB on $($sysVol.ID)"
    }

    $secActive = @($d.SecItems | Where-Object { $_.Active }).Count
    $ctrl['KpiSecVal'].Text = "$secActive / $($d.SecItems.Count)"
    $ctrl['KpiSecSub'].Text = "TPM, VBS, HVCI & Defender audited"

    if ($d.IsCleanupRun) {
        $ctrl['KpiMaintTitle'].Text       = 'Space Reclaimed'
        $ctrl['KpiMaintVal'].Text         = $d.ReclaimedStr
        $ctrl['KpiMaintSub'].Text         = "Cleaned $([char]0x2022) Free on $($env:SystemDrive) $($d.FreeAfterStr)"
        $ctrl['TxtMaintBannerTitle'].Text = 'Weekly Maintenance & Safe Cleanup Complete'
        $ctrl['TxtMaintSpaceLabel'].Text  = 'NET SPACE RECLAIMED'
    } else {
        $ctrl['KpiMaintTitle'].Text       = 'Reclaimable Space'
        $ctrl['KpiMaintVal'].Text         = $d.ReclaimedStr
        $ctrl['KpiMaintSub'].Text         = "Audit only $([char]0x2022) Click Clean & Optimize to free"
        $ctrl['TxtMaintBannerTitle'].Text = 'Maintenance Preview (Read-Only Audit)'
        $ctrl['TxtMaintSpaceLabel'].Text  = 'EST. RECLAIMABLE'
    }

    $ctrl['SysInfoPanel'].Children.Clear()
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "Hardware Model" $d.HwModel)) | Out-Null
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "Operating System" $d.OS)) | Out-Null
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "System Uptime" $d.Uptime)) | Out-Null
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "Reboot Flag" $d.RebootFlag)) | Out-Null
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "Last Windows Patch" $d.LastHotfix)) | Out-Null
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "Power Plan" $d.PowerPlan)) | Out-Null
    $ctrl['SysInfoPanel'].Children.Add((New-KVRow "Battery Health" $d.Battery)) | Out-Null

    $ctrl['DeductionsPanel'].Children.Clear()
    if ($d.Deductions.Count -eq 0) {
        $b = New-Object System.Windows.Controls.Border
        $b.CornerRadius = New-Object System.Windows.CornerRadius(6); $b.Padding = New-Object System.Windows.Thickness(12)
        $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'OkBgBrush')
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = "All systems nominal! No health, security, or stability deductions were recorded."
        $t.TextWrapping = 'Wrap'; $t.FontSize = 12.5
        $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'OkFgBrush')
        $b.Child = $t
        $ctrl['DeductionsPanel'].Children.Add($b) | Out-Null
    } else {
        foreach ($ded in $d.Deductions) {
            $row = New-Object System.Windows.Controls.Grid
            $row.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
            $badge = New-Badge "-$($ded.Points) pts" "Bad"
            $badge.HorizontalAlignment = 'Left'
            $txt = New-Object System.Windows.Controls.TextBlock
            $txt.Text = $ded.Reason; $txt.FontSize = 12.5; $txt.Margin = New-Object System.Windows.Thickness(72, 2, 0, 0); $txt.TextWrapping = 'Wrap'
            $row.Children.Add($badge) | Out-Null; $row.Children.Add($txt) | Out-Null
            $ctrl['DeductionsPanel'].Children.Add($row) | Out-Null
        }
    }

    # Compute Page
    $ctrl['TxtCpuName'].Text   = $d.CpuName
    $ctrl['TxtCpuTopo'].Text   = $d.CpuTopo
    $ctrl['TxtCpuPct'].Text    = "$($d.CpuLoad)%"
    $ctrl['BarCpu'].Value      = $d.CpuLoad
    $ctrl['TxtRamDetail'].Text = "$($d.RamUsed) GB used of $($d.RamTotal) GB"
    $ctrl['TxtPagefile'].Text  = $d.Pagefile
    $ctrl['TxtRamPct'].Text    = "$($d.RamPct)%"
    $ctrl['BarRam'].Value      = $d.RamPct

    $ctrl['TopRamPanel'].Children.Clear()
    $maxR = [math]::Max(1, ($d.TopRam | Select-Object -First 1).MB)
    foreach ($p in $d.TopRam) {
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = New-Object System.Windows.Thickness(0,0,0,10)
        $g = New-Object System.Windows.Controls.Grid; $g.Margin = New-Object System.Windows.Thickness(0,0,0,4)
        $n = New-Object System.Windows.Controls.TextBlock; $n.Text = $p.Name; $n.FontSize = 12.5
        $v = New-Object System.Windows.Controls.TextBlock; $v.Text = "$($p.MB) MB"; $v.FontSize = 12; $v.HorizontalAlignment = 'Right'
        $v.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextMutedBrush')
        $g.Children.Add($n) | Out-Null; $g.Children.Add($v) | Out-Null
        $pb = New-Object System.Windows.Controls.ProgressBar; $pb.Height = 5; $pb.Maximum = $maxR; $pb.Value = $p.MB; $pb.BorderThickness = 0
        $pb.SetResourceReference([System.Windows.Controls.ProgressBar]::ForegroundProperty, 'AccentBrush')
        $pb.SetResourceReference([System.Windows.Controls.ProgressBar]::BackgroundProperty, 'TrackBrush')
        $sp.Children.Add($g) | Out-Null; $sp.Children.Add($pb) | Out-Null
        $ctrl['TopRamPanel'].Children.Add($sp) | Out-Null
    }

    $ctrl['TopCpuPanel'].Children.Clear()
    $maxC = [math]::Max(1, ($d.TopCpu | Select-Object -First 1).Sec)
    foreach ($p in $d.TopCpu) {
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = New-Object System.Windows.Thickness(0,0,0,10)
        $g = New-Object System.Windows.Controls.Grid; $g.Margin = New-Object System.Windows.Thickness(0,0,0,4)
        $n = New-Object System.Windows.Controls.TextBlock; $n.Text = $p.Name; $n.FontSize = 12.5
        $v = New-Object System.Windows.Controls.TextBlock; $v.Text = "$($p.Sec) s"; $v.FontSize = 12; $v.HorizontalAlignment = 'Right'
        $v.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextMutedBrush')
        $g.Children.Add($n) | Out-Null; $g.Children.Add($v) | Out-Null
        $pb = New-Object System.Windows.Controls.ProgressBar; $pb.Height = 5; $pb.Maximum = $maxC; $pb.Value = $p.Sec; $pb.BorderThickness = 0
        $pb.SetResourceReference([System.Windows.Controls.ProgressBar]::ForegroundProperty, 'InfoFgBrush')
        $pb.SetResourceReference([System.Windows.Controls.ProgressBar]::BackgroundProperty, 'TrackBrush')
        $sp.Children.Add($g) | Out-Null; $sp.Children.Add($pb) | Out-Null
        $ctrl['TopCpuPanel'].Children.Add($sp) | Out-Null
    }

    # Storage Page
    $ctrl['VolumesPanel'].Children.Clear()
    foreach ($v in $d.Volumes) {
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = New-Object System.Windows.Thickness(0,0,0,14)
        $g  = New-Object System.Windows.Controls.Grid; $g.Margin = New-Object System.Windows.Thickness(0,0,0,6)
        $leftT = New-Object System.Windows.Controls.TextBlock
        $leftT.Text = "$($v.ID)  $($v.Label) ($($v.FS))"; $leftT.FontSize = 13; $leftT.FontWeight = 'SemiBold'
        $rightP = New-Object System.Windows.Controls.StackPanel; $rightP.Orientation = 'Horizontal'; $rightP.HorizontalAlignment = 'Right'
        $szT = New-Object System.Windows.Controls.TextBlock
        $szT.Text = "$($v.FreeGB) GB free / $($v.SizeGB) GB   "; $szT.FontSize = 12.5; $szT.VerticalAlignment = 'Center'
        $szT.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextSecondaryBrush')
        $vk = if ($v.FreePct -lt 10) { 'Bad' } elseif ($v.FreePct -lt 15) { 'Warn' } else { 'Ok' }
        $rightP.Children.Add($szT) | Out-Null; $rightP.Children.Add((New-Badge "$($v.FreePct)% Free" $vk)) | Out-Null
        $g.Children.Add($leftT) | Out-Null; $g.Children.Add($rightP) | Out-Null

        $pb = New-Object System.Windows.Controls.ProgressBar; $pb.Height = 7; $pb.Maximum = 100; $pb.Value = $v.UsedPct; $pb.BorderThickness = 0
        $pb.SetResourceReference([System.Windows.Controls.ProgressBar]::ForegroundProperty, "${vk}FgBrush")
        $pb.SetResourceReference([System.Windows.Controls.ProgressBar]::BackgroundProperty, 'TrackBrush')
        $sp.Children.Add($g) | Out-Null; $sp.Children.Add($pb) | Out-Null
        $ctrl['VolumesPanel'].Children.Add($sp) | Out-Null
    }

    $ctrl['PhysicalDisksPanel'].Children.Clear()
    $bull = [char]0x2022
    foreach ($pd in $d.PhysDisks) {
        $b = New-Object System.Windows.Controls.Border
        $b.CornerRadius = New-Object System.Windows.CornerRadius(6); $b.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10); $b.Margin = New-Object System.Windows.Thickness(0,0,0,8)
        $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'CardAltBrush')
        $g = New-Object System.Windows.Controls.Grid
        $sp = New-Object System.Windows.Controls.StackPanel
        $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = "$($pd.Name)  ($($pd.Media) $bull $($pd.Bus) $bull $($pd.SizeGB) GB)"; $t1.FontSize = 13; $t1.FontWeight = 'SemiBold'
        $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = $pd.Telemetry; $t2.FontSize = 12; $t2.Margin = New-Object System.Windows.Thickness(0,2,0,0)
        $t2.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextMutedBrush')
        $sp.Children.Add($t1) | Out-Null; $sp.Children.Add($t2) | Out-Null
        $bdg = New-Badge $pd.Health $(if($pd.IsHealthy){'Ok'}else{'Bad'})
        $bdg.HorizontalAlignment = 'Right'
        $g.Children.Add($sp) | Out-Null; $g.Children.Add($bdg) | Out-Null
        $b.Child = $g
        $ctrl['PhysicalDisksPanel'].Children.Add($b) | Out-Null
    }
    $ctrl['TxtTrimStatus'].Text = $d.TrimStatus
    $ctrl['TxtVssStatus'].Text  = $d.VssStatus

    # Security Matrix Page
    $ctrl['TxtSecSummary'].Text = "$secActive of $($d.SecItems.Count) Controls Active"
    $ctrl['SecMatrixGrid'].Children.Clear()
    foreach ($si in $d.SecItems) {
        $tile = New-Object System.Windows.Controls.Border
        $tile.CornerRadius = New-Object System.Windows.CornerRadius(6)
        $tile.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
        $tile.Margin = New-Object System.Windows.Thickness(4)
        $tile.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'CardAltBrush')

        $g = New-Object System.Windows.Controls.Grid
        $t1 = New-Object System.Windows.Controls.TextBlock
        $t1.Text = $si.Label; $t1.FontSize = 13; $t1.VerticalAlignment = 'Center'
        $kind = if ($si.Active) { 'Ok' } elseif ($si.WarnOnly) { 'Warn' } else { 'Bad' }
        $bdg = New-Badge $si.Detail $kind
        $bdg.HorizontalAlignment = 'Right'
        $g.Children.Add($t1) | Out-Null; $g.Children.Add($bdg) | Out-Null
        $tile.Child = $g
        $ctrl['SecMatrixGrid'].Children.Add($tile) | Out-Null
    }

    $ctrl['NetworkPanel'].Children.Clear()
    $ctrl['NetworkPanel'].Children.Add((New-KVRow "Active Adapter" $d.ActiveNic)) | Out-Null
    $ctrl['NetworkPanel'].Children.Add((New-KVRow "IPv4 / Gateway" "$($d.IPv4)  ->  $($d.Gateway)")) | Out-Null
    $ctrl['NetworkPanel'].Children.Add((New-KVRow "External Ping (1.1.1.1)" $d.ExtPing)) | Out-Null
    $ctrl['NetworkPanel'].Children.Add((New-KVRow "DNS Resolution" $d.DnsStatus)) | Out-Null
    $fwTxt = ($d.FwProfiles | ForEach-Object { "$($_.Name): $(if($_.Enabled){'Enabled'}else{'DISABLED'})" }) -join '   |   '
    $ctrl['NetworkPanel'].Children.Add((New-KVRow "Windows Firewall" $fwTxt)) | Out-Null

    # Stability & Events Page
    $ctrl['TxtDismVal'].Text = $d.DismTxt
    $ctrl['TxtDismVal'].SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if($d.DismOK){'OkFgBrush'}else{'BadFgBrush'}))
    $ctrl['TxtSysErrVal'].Text = "$($d.SysErrCount)"
    $ctrl['TxtAppCrashVal'].Text = "$($d.AppErrCount)"
    $ctrl['TxtHwErrVal'].Text = "$($d.Kp41Count) / $($d.WheaCount)"

    $ctrl['ServicesPanel'].Children.Clear()
    if ($d.FailedSvc.Count -eq 0) {
        $ctrl['ServicesPanel'].Children.Add((New-Badge "All Immediate Automatic Services Running" "Ok")) | Out-Null
        $st = New-Object System.Windows.Controls.TextBlock
        $st.Text = "$($d.TrigSvcCount) delayed or trigger-start service(s) parked cleanly (ExitCode 0/1077)."
        $st.FontSize = 12.5; $st.TextWrapping = 'Wrap'; $st.Margin = New-Object System.Windows.Thickness(0, 10, 0, 0)
        $st.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextSecondaryBrush')
        $ctrl['ServicesPanel'].Children.Add($st) | Out-Null
    } else {
        foreach ($fs in $d.FailedSvc) {
            $ctrl['ServicesPanel'].Children.Add((New-KVRow $fs.Name "Stopped (ExitCode $($fs.ExitCode))")) | Out-Null
        }
    }

    $ctrl['StartupPanel'].Children.Clear()
    $ctrl['StartupPanel'].Children.Add((New-KVRow "Registered Items" "$($d.StartupItems.Count) auto-startup entries")) | Out-Null
    foreach ($su in ($d.StartupItems | Select-Object -First 6)) {
        $ctrl['StartupPanel'].Children.Add((New-KVRow $su.Scope $su.Name)) | Out-Null
    }

    if ($d.Events.Count -eq 0) {
        $ctrl['EventsEmptyBanner'].Visibility = 'Visible'
        $ctrl['EventsDataGrid'].Visibility    = 'Collapsed'
        $ctrl['EventsDataGrid'].ItemsSource   = $null
    } else {
        $ctrl['EventsEmptyBanner'].Visibility = 'Collapsed'
        $ctrl['EventsDataGrid'].Visibility    = 'Visible'
        $ctrl['EventsDataGrid'].ItemsSource   = $d.Events
    }

    # Maintenance Page
    $ctrl['TxtReclaimedTotal'].Text = $d.ReclaimedStr
    $ctrl['TxtFreeAfter'].Text      = $d.FreeAfterStr
    $ctrl['MaintDataGrid'].ItemsSource = $d.MaintRows

    $ctrl['LoadingOverlay'].Visibility = 'Collapsed'
    if ($TargetPage -eq 'PageMaint') {
        $ctrl['NavMaint'].IsChecked = $true
        Show-Page 'PageMaint' 'Weekly Maintenance & Safe Cleanup'
        Show-Toast "Cleanup & optimization complete ($($d.ReclaimedStr) reclaimed)"
    } else {
        $ctrl['NavOverview'].IsChecked = $true
        Show-Page 'PageOverview' 'System Overview'
    }
}

# =======================================================================
# SEARCH, COPY, AUDIT & CLEAN INTERACTIONS
# =======================================================================
$ctrl['TxtEventSearch'].Add_TextChanged({
    if (-not $script:LatestData -or $script:LatestData.Events.Count -eq 0) { return }
    $q = $ctrl['TxtEventSearch'].Text.Trim()
    if ([string]::IsNullOrEmpty($q)) {
        $ctrl['EventsDataGrid'].ItemsSource = $script:LatestData.Events
    } else {
        $filtered = @($script:LatestData.Events | Where-Object {
            $_.Source -like "*$q*" -or $_.Message -like "*$q*" -or "$($_.Id)" -like "*$q*"
        })
        $ctrl['EventsDataGrid'].ItemsSource = $filtered
    }
})

$ctrl['BtnCopy'].Add_Click({
    if (-not $script:LatestData) { return }
    $d = $script:LatestData
    $secActive = @($d.SecItems | Where-Object { $_.Active }).Count
    $spaceLabel = if ($d.IsCleanupRun) { 'Space Reclaimed' } else { 'Est. Reclaimable' }
    $summary = @"
$($d.OSName) Health Summary - $($d.HostName) ($($d.Timestamp))
Score: $($d.Score)/100 (Grade $($d.Grade))
OS: $($d.OS) | Uptime: $($d.Uptime) | Reboot: $($d.RebootFlag)
CPU: $($d.CpuLoad)% | RAM: $($d.RamUsed)/$($d.RamTotal) GB ($($d.RamPct)%)
Security Controls Active: $secActive/$($d.SecItems.Count)
DISM: $($d.DismTxt) | 24h Sys Errors: $($d.SysErrCount) | 7d KP41/WHEA: $($d.Kp41Count)/$($d.WheaCount)
${spaceLabel}: $($d.ReclaimedStr) | System Drive Free: $($d.FreeAfterStr)
"@
    [System.Windows.Clipboard]::SetText($summary)
    Show-Toast "Health summary copied to clipboard"
})

$script:WorkerRS         = $null
$script:WorkerPS         = $null
$script:WorkerHandle     = $null
$script:PollHandled      = $false
$script:PendingPage      = 'PageOverview'

$script:PollTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:PollTimer.Interval = [TimeSpan]::FromMilliseconds(80)
$script:PollTimer.Add_Tick({
    $ctrl['LoadBar'].Value     = $script:Sync.Pct
    $ctrl['LoadPctText'].Text  = "$($script:Sync.Pct)%"
    $ctrl['LoadStepText'].Text = $script:Sync.Status

    if ($script:Sync.Done -and -not $script:PollHandled) {
        $script:PollHandled = $true
        $script:PollTimer.Stop()

        try {
            if ($script:WorkerPS -and $script:WorkerHandle) { $null = $script:WorkerPS.EndInvoke($script:WorkerHandle) }
        } catch {}
        try {
            if ($script:WorkerPS) { $script:WorkerPS.Dispose(); $script:WorkerPS = $null }
            if ($script:WorkerRS) { $script:WorkerRS.Close(); $script:WorkerRS.Dispose(); $script:WorkerRS = $null }
        } catch {}

        $ctrl['BtnAudit'].IsEnabled = $true
        $ctrl['BtnClean'].IsEnabled = $true

        if ($script:Sync.Error) {
            $ctrl['LoadingOverlay'].Visibility = 'Collapsed'
            [System.Windows.MessageBox]::Show("Audit error: $($script:Sync.Error)", "System Health", "OK", "Error") | Out-Null
        } elseif ($script:Sync.Data) {
            Render-Dashboard $script:Sync.Data $script:PendingPage
        }
    }
})

function Start-AuditRunspace {
    param([bool]$RunCleanup = $false, [string]$TargetPage = 'PageOverview')
    if ($script:PollTimer.IsEnabled) { $script:PollTimer.Stop() }
    $script:PollHandled = $false
    $script:PendingPage = $TargetPage

    $ctrl['BtnAudit'].IsEnabled = $false
    $ctrl['BtnClean'].IsEnabled = $false

    if ($RunCleanup) {
        $ctrl['TxtLoadingTitle'].Text = "Cleaning & Optimizing $osDisplayName"
        $ctrl['TxtLoadingFoot'].Text  = "Running safe cleanup, drive optimization & Defender signature update"
    } else {
        $ctrl['TxtLoadingTitle'].Text = "Auditing $osDisplayName Telemetry"
        $ctrl['TxtLoadingFoot'].Text  = "Read-only system health & security audit"
    }

    $ctrl['LoadingOverlay'].Visibility = 'Visible'
    $ctrl['LoadBar'].Value = 5
    $ctrl['LoadPctText'].Text = '5%'
    $ctrl['LoadStepText'].Text = 'Starting diagnostic engine...'

    $script:Sync.Pct    = 5
    $script:Sync.Status = 'Starting diagnostic engine...'
    $script:Sync.Done   = $false
    $script:Sync.Error  = $null
    $script:Sync.Data   = $null

    $script:WorkerRS = [runspacefactory]::CreateRunspace()
    $script:WorkerRS.ApartmentState = 'STA'
    $script:WorkerRS.ThreadOptions  = 'ReuseThread'
    $script:WorkerRS.Open()

    $script:WorkerPS = [PowerShell]::Create()
    $script:WorkerPS.Runspace = $script:WorkerRS
    $null = $script:WorkerPS.AddScript($workerScript).AddArgument($script:Sync).AddArgument($RunCleanup)
    $script:WorkerHandle = $script:WorkerPS.BeginInvoke()

    $script:PollTimer.Start()
}

$ctrl['BtnAudit'].Add_Click({
    if ($script:Sync.Done -eq $true -or $null -eq $script:LatestData) {
        Start-AuditRunspace -RunCleanup $false -TargetPage 'PageOverview'
    }
})

$ctrl['BtnClean'].Add_Click({
    if ($script:Sync.Done -eq $true -or $null -eq $script:LatestData) {
        Start-AuditRunspace -RunCleanup $true -TargetPage 'PageMaint'
    }
})

$window.Add_ContentRendered({ Start-AuditRunspace -RunCleanup $false -TargetPage 'PageOverview' })
$window.Add_Closed({
    try { $script:PollTimer.Stop() } catch {}
})

$null = $window.ShowDialog()

