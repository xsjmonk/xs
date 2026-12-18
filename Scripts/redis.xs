import System.IO.File as File
import Ex.Console as Console
import System.Collections.ArrayList as Array;
import System.String as String;
import System.Collections.Generic.Dictionary`2[System.String,System.Object] as Dictionary
import System.DateTime as DateTime;
import System.Collections.ArrayList as ArrayList
import Spectre.Console.AnsiConsole as AnsiConsole
import System.StringSplitOptions as SOption
import tools.xst

// Settings in one global object. Colors are the colors property.
// redisPassword: AUTH password for redis-cli. Empty or blank means no AUTH is sent.
@cfg = new {
	topVisitedLimit: 500,
	redisHost: "127.0.0.1",
	redisPort: 6379,
	redisPassword: "",
	redisExe: "C:\\Program Files\\Redis\\redis-cli.exe",
	colors: new { lightBlue: "20AAFF", cyan: "38D6E2", pink: "F79898", crimson: "CC3768", purple: "B733F6" }
};

string jsonFileName = clr.System.IO.Path.Combine(clr.System.IO.Path.GetTempPath(), clr.System.IO.Path.GetRandomFileName() & ".json");
string ip = [p1];
if(clr.String.IsNullOrEmpty(ip)) {
	ip = clr.Console.Ask("What ip to look up? \r\n");
}

_ Run(Command(jsonFileName, ip));
string json = clr.File.ReadAllText(jsonFileName);

mark(@cfg.colors.lightBlue, "Deserialize json " & jsonFileName);
ParseJsonAndDisplay(json);

clr.File.Delete(jsonFileName);

=> null;

void ParseJsonAndDisplay(json) {
	var ip_counts = (clr.ArrayList)clr.Ex.Json.Deserialize((string)json, jsonTemplates());
	ip_counts = where(orderby(ip_counts), "Int32(it.Count) > 0");
	var dto = Dto();
	for(int i = 0; i < ip_counts.Count; i++) {
		dto = ip_counts[i];
		mark(@cfg.colors.cyan, "Get Ip: " & dto.Ip);
		dto.Country = RunRedis("--raw HGET \"IpCountry:" & dto.Ip & "\" " & "\"IpCountry:" & dto.Ip & "\"").ToString().Trim();
	}

	if(ip_counts.Count > 0) { toTable(ip_counts); }
	else { mark(@cfg.colors.pink, "No record"); }
}

func Command(fileName, ip) {
	StringBuilder s = <<<

$redisHost = "__REDIS_HOST__"
$redisPort = __REDIS_PORT__
$redisExe = "__REDIS_EXE__"
$redisPassword = "__REDIS_PASSWORD__"
$authArgs = @(); if ($redisPassword -ne "") { $authArgs = @("-a", $redisPassword, "--no-auth-warning") }
$topVisitedLimit = __TOP_LIMIT__
$results = @()

$ipKeys = & $redisExe -h $redisHost -p $redisPort @authArgs KEYS ipvisits:ip_to_be_replaced* | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

foreach ($ipKey in $ipKeys) {
    [Console]::Error.WriteLine("Processing ${ipKey}...")
    try {
        $visits = & $redisExe -h $redisHost -p $redisPort @authArgs HGET $ipKey visits
        $userAgent = & $redisExe -h $redisHost -p $redisPort @authArgs HGET $ipKey useragent
        $ip = $ipKey -replace '^ipvisits:', ''

        if ($ip -match '^\d+') {
            $results += [PSCustomObject]@{
                Ip = $ip
                Count = [int]$visits
                UserAgent = $userAgent
                Country = ""
            }
            if ($results.Count -ge $topVisitedLimit) { break }
        } else {
            [Console]::Error.WriteLine("Invalid visits value for ${ipKey}: '$visits'")
        }
    } catch {
        [Console]::Error.WriteLine("Failed to process ${ipKey}: $($_.Exception.Message)")
    }
}


$jsonArray = if ($results.Count -eq 0) {
		'[]'
} elseif ($results.Count -eq 1) {
		"[$($results | ConvertTo-Json -Depth 2 -Compress)]"
} else {
		$results | ConvertTo-Json -Depth 2 -Compress
}

[Console]::Error.WriteLine("Output json ...")
Set-Content -Path "my_file_name" -Value $jsonArray -Encoding UTF8


	>>>;
	_ s.Replace("my_file_name", fileName.ToString().Replace("\\", "\\\\"));
	_ s.Replace("ip_to_be_replaced", ip.ToString());
	_ s.Replace("__REDIS_HOST__", @cfg.redisHost);
	_ s.Replace("__REDIS_PORT__", @cfg.redisPort.Str());
	_ s.Replace("__REDIS_EXE__", @cfg.redisExe);
	_ s.Replace("__REDIS_PASSWORD__", TextOf(@cfg.redisPassword));
	_ s.Replace("__TOP_LIMIT__", @cfg.topVisitedLimit.Str());
	=> s;
}


func Dto() {
	=> new {Count = 1, Ip= "", Country: "", UserAgent= "" };
}



func getDtoPropNames() {
	var template = Dto();
	var props = getDtoProps();
	return props.select("it.Name"); // Select only property name as a string
}

func getDtoProps() {
	var template = Dto();
	var props = template.GetType()
									.GetProperties(
										clr.System.Reflection.BindingFlags.Public 
										| clr.System.Reflection.BindingFlags.Instance
									).Arr();
	return props;
}

func jsonTemplates() {
	=> [Dto()];
}

func RunRedis(command) {
	var p = new clr.System.Diagnostics.Process();
	p.StartInfo.WindowStyle = clr.System.Diagnostics.ProcessWindowStyle.Minimized;
	p.StartInfo.CreateNoWindow = true;
	p.StartInfo.UseShellExecute = false;
	p.StartInfo.RedirectStandardOutput = true;
	p.StartInfo.RedirectStandardError = true;
	p.StartInfo.FileName = @cfg.redisExe;
	string pw = TextOf(@cfg.redisPassword);
	string auth = "";
	if(pw != "") { auth = " -a " & pw & " --no-auth-warning"; }
	p.StartInfo.Arguments = "-h " & @cfg.redisHost & " -p " & @cfg.redisPort & auth & " " & command;
	p.Start();

	var outputStream = p.StandardOutput.BaseStream;
	var ms = new clr.System.IO.MemoryStream();
	outputStream.CopyTo(ms);

	p.WaitForExit();

	outputStream.Dispose();
	p.Dispose();
	=> clr.System.Text.Encoding.UTF8.GetString(ms.ToArray());
}

func GetIPCounts(keys) {
	var a = (clr.System.Collections.ArrayList) keys;
	var counts = new clr.System.Collections.ArrayList();
	int count = 0;
	for(int i=0; i < a.Count; i++) {
		count = clr.System.Int32.Parse(RunRedis("hget " & a.get_item(i) & " visits").ToString());
		counts.Add(count);
		clr.System.Console.WriteLine(a.get_item(i) & ": " & count );
	}
	=> counts;
}

func GetIndexOfMaxValue(array) {
	var a = (clr.System.Collections.ArrayList) array;
	int max = 1, value=0, index = 0;
	for(int i=0; i < a.Count; i++) {
		value = clr.System.Int32.Parse(a.get_item(i).ToString());
		if(max < value) {
			max = value;
			index = i;
		}
	}
	return index;
}

func Run(command) {
	var runner = clr.Ex.Powershell.Run(command.ToString(), null);
	return runner.StandardOutput;
}
