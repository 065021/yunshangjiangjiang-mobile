$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$tools = Join-Path $root '.tools'
$localJava = Get-ChildItem -LiteralPath $tools -Directory -Filter 'jdk-*' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($localJava) { $env:JAVA_HOME = $localJava.FullName }
if (-not $env:JAVA_HOME -or -not (Test-Path -LiteralPath (Join-Path $env:JAVA_HOME 'bin\java.exe'))) { throw '需要 JDK 17；设置 JAVA_HOME 或将 JDK 解压到 android_app/.tools。' }
$localSdk = Join-Path $tools 'sdk'
if (Test-Path -LiteralPath $localSdk) { $env:ANDROID_HOME = $localSdk }
if (-not $env:ANDROID_HOME -or -not (Test-Path -LiteralPath (Join-Path $env:ANDROID_HOME 'platforms\android-34\android.jar'))) { throw '需要 Android SDK Platform 34 和 Build Tools 34.0.0，设置 ANDROID_HOME。' }
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:GRADLE_USER_HOME = Join-Path $tools 'gradle-home'
$gradleFile = Join-Path $tools 'gradle-8.7\bin\gradle.bat'
if (-not (Test-Path -LiteralPath $gradleFile)) {
    $gradle = Get-Command gradle -ErrorAction SilentlyContinue
    if (-not $gradle) { throw '需要 Gradle 8.7。请安装 Gradle 或将它解压到 android_app/.tools。' }
    $gradleFile = $gradle.Source
}
$testOutput = Join-Path $tools 'address-tests'
New-Item -ItemType Directory -Force -Path $testOutput | Out-Null
& (Join-Path $env:JAVA_HOME 'bin\javac.exe') -encoding UTF-8 -d $testOutput (Join-Path $root 'app\src\main\java\cn\campus\jiangjiang\NetworkAddress.java') (Join-Path $root 'tests\NetworkAddressTest.java')
if ($LASTEXITCODE -ne 0) { throw '地址测试编译失败' }
& (Join-Path $env:JAVA_HOME 'bin\java.exe') -cp $testOutput cn.campus.jiangjiang.NetworkAddressTest
if ($LASTEXITCODE -ne 0) { throw '地址测试失败' }
& $gradleFile -p $root --no-daemon assembleDebug
if ($LASTEXITCODE -ne 0) { throw 'Android 构建失败' }
$outDir = Join-Path (Split-Path $root -Parent) 'dist\Android'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$apk = Join-Path $outDir '云上江江-Android.apk'
Copy-Item -LiteralPath (Join-Path $root 'app\build\outputs\apk\debug\app-debug.apk') -Destination $apk -Force
Get-FileHash -LiteralPath $apk -Algorithm SHA256 | Format-List
