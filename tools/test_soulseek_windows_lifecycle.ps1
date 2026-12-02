# Real unmanaged ABI regression. Requires the same .NET 9 SDK as the bridge.
# No test packages or server access: empty credentials fail before networking.
# ASCII-only for Windows PowerShell 5.1.
param(
    [ValidateRange(1, 1000)][int]$Iterations = 15,
    [switch]$SkipBridgeBuild
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$bridgeProject = Join-Path $projectRoot 'soulseek-wrapper/desktop/SoulseekDesktop.csproj'
$bridgeAssembly = Join-Path $projectRoot 'soulseek-wrapper/desktop/bin/Release/net9.0/win-x64/soulseek-desktop.dll'

if (-not $SkipBridgeBuild) {
    & dotnet build $bridgeProject -c Release --nologo
    if ($LASTEXITCODE -ne 0) { throw 'Soulseek desktop bridge build failed.' }
}
if (-not (Test-Path -LiteralPath $bridgeAssembly -PathType Leaf)) {
    throw "Bridge assembly not found: $bridgeAssembly"
}

$tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath())
$probeDirectory = Join-Path $tempRoot ('player-soulseek-lifecycle-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $probeDirectory)
try {
    $escapedAssembly = [System.Security.SecurityElement]::Escape($bridgeAssembly)
    @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net9.0</TargetFramework>
    <OutputType>Exe</OutputType>
    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>
  </PropertyGroup>
  <ItemGroup>
    <Reference Include="soulseek-desktop"><HintPath>$escapedAssembly</HintPath></Reference>
  </ItemGroup>
</Project>
"@ | Set-Content -LiteralPath (Join-Path $probeDirectory 'Probe.csproj') -Encoding UTF8

    @'
using System;
using System.Collections.Concurrent;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Soulseek.Wrapper;

internal static unsafe class Program
{
    private static readonly ConcurrentQueue<(long Id, string Json)> Replies = new();
    private static readonly CountdownEvent Done = new(2);
    private static int InvalidCallback;

    [UnmanagedCallersOnly]
    private static void Reply(long requestId, byte* json)
    {
        try
        {
            if (requestId > 0)
            {
                Replies.Enqueue((requestId, Marshal.PtrToStringUTF8((IntPtr)json)));
                Done.Signal();
            }
        }
        catch { Interlocked.Exchange(ref InvalidCallback, 1); }
        finally { ((delegate* unmanaged<byte*, void>)&NativeExports.Free)(json); }
    }

    private static void Invoke(long id, string method, string body)
    {
        var m = Marshal.StringToCoTaskMemUTF8(method);
        var b = Marshal.StringToCoTaskMemUTF8(body);
        try
        {
            ((delegate* unmanaged<long, byte*, byte*, void>)&NativeExports.Call)(id, (byte*)m, (byte*)b);
        }
        finally
        {
            Marshal.FreeCoTaskMem(m);
            Marshal.FreeCoTaskMem(b);
        }
    }

    private static void Check(bool shutdown)
    {
        Replies.Clear();
        Done.Reset(2);
        var submitted = Task.Run(() =>
        {
            if (shutdown)
            {
                Invoke(1, "connect", "{\"username\":\"\",\"password\":\"\"}");
                ((delegate* unmanaged<void>)&NativeExports.Shutdown)();
                Invoke(2, "disconnect", "");
            }
            else
            {
                // Submit from a worker: the old Task.Run implementation's
                // local LIFO queue deterministically started request 2 first.
                Invoke(1, "disconnect", "");
                Invoke(2, "connect", "{\"username\":\"\",\"password\":\"\"}");
            }
        });
        if (!Done.Wait(TimeSpan.FromSeconds(10)) || !submitted.Wait(TimeSpan.FromSeconds(1)))
            throw new Exception("ABI calls blocked or replies were lost");
        submitted.GetAwaiter().GetResult();
        var replies = Replies.ToArray();
        if (InvalidCallback != 0 || !replies.Select(r => r.Id).SequenceEqual(new long[] { 1, 2 }))
            throw new Exception("Expected replies 1,2; got " + string.Join(",", replies.Select(r => r.Id)));
        using var first = JsonDocument.Parse(replies[0].Json);
        using var second = JsonDocument.Parse(replies[1].Json);
        if (first.RootElement.GetProperty("success").GetBoolean() == shutdown ||
            second.RootElement.GetProperty("success").GetBoolean() != shutdown)
            throw new Exception("Unexpected ABI result: " + replies[0].Json + " / " + replies[1].Json);
        if (shutdown && !first.RootElement.GetProperty("errorMessage").GetString().Contains("shut down"))
            throw new Exception("Queued pre-shutdown command executed instead of being invalidated");
    }

    public static int Main(string[] args)
    {
        try
        {
            ThreadPool.GetMinThreads(out _, out var minimumIo);
            ThreadPool.GetMaxThreads(out _, out var maximumIo);
            if (!ThreadPool.SetMinThreads(1, minimumIo) || !ThreadPool.SetMaxThreads(1, maximumIo))
                throw new Exception("Cannot constrain ThreadPool to one worker");
            var init = (delegate* unmanaged<delegate* unmanaged<long, byte*, void>, int>)&NativeExports.Init;
            if (init(&Reply) != 0) throw new Exception("NativeExports.Init failed");
            var iterations = int.Parse(args[0]);
            for (var i = 0; i < iterations; i++) Check(shutdown: false);
            Console.WriteLine("PASS  lifecycle ABI submission order (" + iterations + " iterations)");
            Check(shutdown: true);
            Console.WriteLine("PASS  shutdown rejects queued starts and permits later requests");
            ((delegate* unmanaged<void>)&NativeExports.Shutdown)();
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("FAIL  " + ex);
            return 1;
        }
    }
}
'@ | Set-Content -LiteralPath (Join-Path $probeDirectory 'Program.cs') -Encoding UTF8

    $probeProject = Join-Path $probeDirectory 'Probe.csproj'
    & dotnet build $probeProject -c Release --nologo --ignore-failed-sources
    if ($LASTEXITCODE -ne 0) { throw 'Lifecycle ABI probe build failed.' }
    & dotnet (Join-Path $probeDirectory 'bin/Release/net9.0/Probe.dll') $Iterations
    if ($LASTEXITCODE -ne 0) { throw 'Lifecycle ABI regression failed.' }
}
finally {
    # Verify the exact generated target before recursively deleting temp files.
    $resolvedProbe = [System.IO.Path]::GetFullPath($probeDirectory)
    $expectedParent = [System.IO.Path]::GetDirectoryName($resolvedProbe)
    if ($expectedParent.TrimEnd('\') -ne $tempRoot.TrimEnd('\') -or
        [System.IO.Path]::GetFileName($resolvedProbe) -notmatch '^player-soulseek-lifecycle-[0-9a-f]{32}$') {
        throw "Refusing to delete unexpected probe directory: $resolvedProbe"
    }
    Remove-Item -LiteralPath $resolvedProbe -Recurse -Force
}
