import Ex.Console as Console;
import Ex.Powershell as Powershell;
import System.Collections.ArrayList as ArrayList;
import System.IO.File as File;

var prefsTpl = new { last_install_kind: "User version" };
var prefs = LoadUserConfig("download_latest_cursor.json", prefsTpl);
string installKind = PromptInstallKind(prefs.last_install_kind.ToString());
SaveUserConfig("download_latest_cursor.json", new { last_install_kind: installKind });

@cursorDlConfig = BuildDownloadLatestCursorConfig(installKind);

mark("2B91AF", "Download latest Cursor (Windows x64 " & installKind & ", stable)");

bool ok = true;

if(!EnsureDownloadDriveReady()) {
	ok = false;
}
else {
	int exitCode = RunPowershellStreamed(BuildDownloadLatestCursorPowershell());
	if(exitCode == 2) {
		mark("B8A12F", "Installer already exists; download skipped.");
	}
	else if(exitCode != 0) {
		mark("F65B3B", "Download failed.");
		ok = false;
	}
	else {
		mark("5FD7AF", "Download completed.");
	}
}

=> "Done";

func InstallKindLabels() {
	var labels = new clr.ArrayList();
	labels.Add("User version");
	labels.Add("System version");
	=> labels;
}

func PromptInstallKind(lastKindIn) {
	string lastKind = lastKindIn == null ? "" : lastKindIn.ToString().Trim();
	string defaultKey = "User version";
	if(lastKind == "System version") { defaultKey = "System version"; }

	string selection = clr.Console.Prompt(
		"Cursor Windows installer:",
		InstallKindLabels(),
		defaultKey
	);

	if(selection == "System version") { => "System version"; }
	=> "User version";
}

func CursorApiUrlForInstallKind(installKindIn) {
	string kind = installKindIn.ToString();
	if(kind == "System version") {
		=> "https://cursor.com/api/download?platform=win32-x64&releaseTrack=stable";
	}
	=> "https://cursor.com/api/download?platform=win32-x64-user&releaseTrack=stable";
}

func CursorPlatformLabelForInstallKind(installKindIn) {
	string kind = installKindIn.ToString();
	if(kind == "System version") { => "win32-x64"; }
	=> "win32-x64-user";
}

func DefaultExeNameForInstallKind(installKindIn) {
	string kind = installKindIn.ToString();
	if(kind == "System version") { => "CursorSetup-x64.exe"; }
	=> "CursorUserSetup-x64.exe";
}

func BuildDownloadLatestCursorConfig(installKindIn) {
	string installKind = installKindIn.ToString();
	=> new {
		downloadRoot: "R:\\",
		installKind: installKind,
		cursorApiUrl: CursorApiUrlForInstallKind(installKind),
		platformLabel: CursorPlatformLabelForInstallKind(installKind),
		defaultExeName: DefaultExeNameForInstallKind(installKind),
		aria2MaxConnections: 16,
		aria2Split: 16,
		aria2MinSplitSize: "1M"
	};
}

func EnsureDownloadDriveReady() {
	string root = (@cursorDlConfig -> "downloadRoot").ToString();

	try {
		var drive = new clr.System.IO.DriveInfo(root);
		if(!drive.IsReady) {
			mark("F65B3B", "Download drive is not available. Mount or connect " & root & " and try again.");
			=> false;
		}
		if(!clr.System.IO.Directory.Exists(root)) {
			mark("F65B3B", "Download folder does not exist: " & root);
			=> false;
		}
	}
	catch {
		mark("F65B3B", "Download drive is not available. Mount or connect " & root & " and try again.");
		=> false;
	}

	mark("5FD7AF", "Download folder OK: " & root);
	=> true;
}

func EscapePsSingleQuoted(valueIn) {
	string value = valueIn.ToString();
	=> value.Replstr("'", "''");
}

func GetDownloadLatestCursorPsTemplate() {
	=> <<<
& {
	$ErrorActionPreference = 'Continue';
	$ProgressPreference = 'SilentlyContinue';
	$downloadRoot = '@@DOWNLOAD_ROOT@@';
	$apiUrl = '@@API_URL@@';
	$platformLabel = '@@PLATFORM_LABEL@@';
	$defaultExeName = '@@DEFAULT_EXE@@';
	$maxConn = @@MAX_CONN@@;
	$split = @@SPLIT@@;
	$minSplit = '@@MIN_SPLIT@@';
	function Get-Aria2Path {
		$cmd = Get-Command aria2c.exe -ErrorAction SilentlyContinue;
		if ($cmd) { return $cmd.Source };
		$candidates = @(
			(Join-Path $env:ProgramFiles 'Aria2\aria2c.exe'),
			(Join-Path ${env:ProgramFiles(x86)} 'Aria2\aria2c.exe'),
			(Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\aria2c.exe')
		);
		foreach ($c in $candidates) {
			if (Test-Path -LiteralPath $c) { return $c };
		};
		return $null;
	};
	$aria2 = Get-Aria2Path;
	if (-not $aria2) {
		Write-Output 'aria2c not found on PATH or in common install locations.';
		Write-Output 'Install aria2 (e.g. winget install aria2) and ensure aria2c.exe is on PATH.';
		exit 1;
	};
	Write-Output ('Using aria2: ' + $aria2);
	Write-Output ('Resolving latest Cursor ' + $platformLabel + ' from: ' + $apiUrl);
	$meta = Invoke-RestMethod -Uri $apiUrl -UseBasicParsing;
	if (-not $meta.downloadUrl) {
		Write-Output 'API response did not include downloadUrl.';
		exit 1;
	};
	$downloadUrl = [string]$meta.downloadUrl;
	$version = [string]$meta.version;
	$fileName = [IO.Path]::GetFileName(([Uri]$downloadUrl).LocalPath);
	if ([string]::IsNullOrWhiteSpace($fileName)) { $fileName = $defaultExeName };
	Write-Output ('Version: ' + $version);
	Write-Output ('URL: ' + $downloadUrl);
	$dest = Join-Path $downloadRoot $fileName;
	Write-Output ('Destination: ' + $dest);
	if (Test-Path -LiteralPath $dest) {
		Write-Output '';
		Write-Output ('Installer already exists (no download): ' + $dest);
		exit 2;
	};
	Write-Output '';

	# Size of the file, for the progress lines. 0 when the server does not send Content-Length.
	$total = [int64]0;
	try {
		$head = Invoke-WebRequest -Uri $downloadUrl -Method Head -UseBasicParsing;
		$total = [int64]([string]$head.Headers['Content-Length']);
	} catch { $total = [int64]0 };

	# aria2 writes to log files, not to the console. Its progress redraw and color codes never reach the console.
	# This script reads the logs every second and writes plain lines (ANSI codes and carriage returns removed).
	$logOut = Join-Path $env:TEMP 'download_latest_cursor_aria2_out.log';
	$logErr = Join-Path $env:TEMP 'download_latest_cursor_aria2_err.log';
	Remove-Item -LiteralPath $logOut, $logErr -ErrorAction SilentlyContinue;
	# Started through cmd.exe, which writes aria2's output to the log files and returns aria2's exit code.
	# (Start-Process did not return an exit code in this setup.)
	$cmdLine = '""' + $aria2 + '" -d ' + $downloadRoot + ' -o ' + $fileName + ' -x ' + [string]$maxConn + ' -s ' + [string]$split + ' -k ' + $minSplit + ' --file-allocation=none --show-console-readout=false --summary-interval=0 --console-log-level=notice "' + $downloadUrl + '" > "' + $logOut + '" 2> "' + $logErr + '""';
	$psi = New-Object System.Diagnostics.ProcessStartInfo;
	$psi.FileName = 'cmd.exe';
	$psi.Arguments = '/c ' + $cmdLine;
	$psi.UseShellExecute = $false;
	$psi.CreateNoWindow = $true;
	$proc = [System.Diagnostics.Process]::Start($psi);

	$esc = [char]27;
	$state = @{ out = [int64]0; err = [int64]0; outRem = ''; errRem = '' };

	function Emit-Clean($text) {
		$clean = ([string]$text) -replace ($esc + '\[[0-9;]*[A-Za-z]'), '';
		$clean = $clean -replace "`r", '';
		$clean = $clean.Trim();
		if ($clean -ne '') { Write-Output $clean };
	};

	function Emit-New($path, $key) {
		if (-not (Test-Path -LiteralPath $path)) { return };
		$fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite);
		try {
			[void]$fs.Seek($state[$key], [IO.SeekOrigin]::Begin);
			$ms = New-Object IO.MemoryStream;
			$fs.CopyTo($ms);
			$state[$key] = $state[$key] + $ms.Length;
		} finally { $fs.Close() };
		$chunk = [string]$state[$key + 'Rem'] + [Text.Encoding]::UTF8.GetString($ms.ToArray());
		$parts = @($chunk -split "`r`n|`n|`r");
		$state[$key + 'Rem'] = $parts[$parts.Count - 1];
		for ($i = 0; $i -lt $parts.Count - 1; $i++) { Emit-Clean $parts[$i] };
	};

	$lastStep = -1;
	while (-not $proc.HasExited) {
		Start-Sleep -Seconds 1;
		Emit-New $logOut 'out';
		Emit-New $logErr 'err';
		if (($total -gt 0) -and (Test-Path -LiteralPath $dest)) {
			$cur = (Get-Item -LiteralPath $dest).Length;
			$pct = [math]::Floor(100 * $cur / $total);
			$step = [math]::Floor($pct / 10);
			if ($step -ne $lastStep) {
				$lastStep = $step;
				Write-Output ('Progress: ' + $pct + '% (' + [math]::Round($cur / 1MB, 1) + ' MB of ' + [math]::Round($total / 1MB, 1) + ' MB)');
			};
		};
	};
	$proc.WaitForExit();
	Emit-New $logOut 'out';
	Emit-New $logErr 'err';
	Emit-Clean $state['outRem'];
	Emit-Clean $state['errRem'];

	$exitCode = $proc.ExitCode;
	if ($null -eq $exitCode) { Write-Output 'aria2 exit code is unknown; treated as failed.'; exit 1 };
	if ($exitCode -ne 0) { Write-Output ('aria2 exited with code ' + $exitCode); exit $exitCode };
	Write-Output '';
	Write-Output ('Saved: ' + $dest);
}
>>> ;
}

func BuildDownloadLatestCursorPowershell() {
	string ps = GetDownloadLatestCursorPsTemplate();
	string downloadRoot = EscapePsSingleQuoted((@cursorDlConfig -> "downloadRoot").ToString());
	string apiUrl = EscapePsSingleQuoted((@cursorDlConfig -> "cursorApiUrl").ToString());
	string platformLabel = EscapePsSingleQuoted((@cursorDlConfig -> "platformLabel").ToString());
	string defaultExe = EscapePsSingleQuoted((@cursorDlConfig -> "defaultExeName").ToString());
	int maxConn = (@cursorDlConfig -> "aria2MaxConnections");
	int split = (@cursorDlConfig -> "aria2Split");
	string minSplit = EscapePsSingleQuoted((@cursorDlConfig -> "aria2MinSplitSize").ToString());

	ps = ps.ReplStr("@@DOWNLOAD_ROOT@@", downloadRoot);
	ps = ps.ReplStr("@@API_URL@@", apiUrl);
	ps = ps.ReplStr("@@PLATFORM_LABEL@@", platformLabel);
	ps = ps.ReplStr("@@DEFAULT_EXE@@", defaultExe);
	ps = ps.ReplStr("@@MAX_CONN@@", maxConn.ToString());
	ps = ps.ReplStr("@@SPLIT@@", split.ToString());
	ps = ps.ReplStr("@@MIN_SPLIT@@", minSplit);

	=> ps;
}

// Runs the PowerShell script and prints its output line by line through mark(), so every line is written the same way.
// Returns the exit code of the script.
func RunPowershellStreamed(psIn) {
	string ps = psIn.ToString();
	var p = new clr.System.Diagnostics.Process();
	p.StartInfo.FileName = "powershell.exe";
	p.StartInfo.Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand "
		& clr.System.Convert.ToBase64String(clr.System.Text.Encoding.Unicode.GetBytes(ps));
	p.StartInfo.UseShellExecute = false;
	p.StartInfo.CreateNoWindow = true;
	p.StartInfo.RedirectStandardOutput = true;
	p.StartInfo.RedirectStandardError = true;
	p.StartInfo.RedirectStandardInput = true;

	p.Start();
	p.StandardInput.Close();
	string line = p.StandardOutput.ReadLine();
	while(line != null) {
		mark("8A8A8A", line);
		line = p.StandardOutput.ReadLine();
	}
	string errText = p.StandardError.ReadToEnd();
	p.WaitForExit();
	int exitCode = p.ExitCode;
	p.Dispose();

	if(!errText.IsEmpty()) { mark("F79898", errText); }
	=> exitCode;
}

func GetUserConfigPath(fileName) {
	string root = clr.System.Environment.GetFolderPath(clr.System.Environment.SpecialFolder.UserProfile);
	string folder = root & "\\xs_config";
	if(!clr.System.IO.Directory.Exists(folder)) {
		clr.System.IO.Directory.CreateDirectory(folder);
	}
	=> folder & "\\" & fileName.ToString();
}

func LoadUserConfig(fileName, templateObj) {
	string path = GetUserConfigPath(fileName);
	var obj = templateObj;
	if(!clr.File.Exists(path)) { => obj; }
	try {
		obj = clr.Ex.Json.Deserialize(clr.File.ReadAllText(path), templateObj);
	}
	catch {
		obj = templateObj;
	}
	=> obj;
}

void SaveUserConfig(fileName, obj) {
	try {
		clr.File.WriteAllText(GetUserConfigPath(fileName), clr.Ex.Json.Serialize(obj));
	}
	catch { }
}

void mark(color, content) {
	clr.Ex.Console.Markup("[#" & color & "]"
		& content.ToString().ReplStr("[", "").ReplStr("]", "").ReplStr("[/]", "")
		& "[/]\r\n"
	);
}
