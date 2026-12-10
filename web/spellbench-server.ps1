# Spellbench Web local server.
# Serves the Spellbench folder at http://localhost:8765 (this computer only), and:
#   - lists your pack pictures          GET  /packs/index.json
#   - lists your background music       GET  /soundtrack/index.json
#   - lists your table mats             GET  /mats/index.json
#   - saves backups to .\backups        POST /api/backup?kind=auto|manual|before-restore
#   - lists backups                     GET  /api/backups
#   - saves card pictures to .\cache    POST /api/cache   {"url": "...", "path": "cache/..."}
#   - relays computer-opponent requests POST /api/ai      (OpenAI, xAI and Google AI only)
# Started by "Start Spellbench Web.bat". Close the window to stop it.

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$port = 8765
$backupDir = Join-Path $root 'backups'
$keepAuto = 30
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$types = @{
  '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8'
  '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.png' = 'image/png'; '.webp' = 'image/webp'; '.gif' = 'image/gif'; '.svg' = 'image/svg+xml'
  '.mp3' = 'audio/mpeg'; '.m4a' = 'audio/mp4'; '.mp4' = 'video/mp4'; '.aac' = 'audio/aac'; '.ogg' = 'audio/ogg'; '.oga' = 'audio/ogg'; '.opus' = 'audio/ogg'
  '.wav' = 'audio/wav'; '.flac' = 'audio/flac'; '.webm' = 'audio/webm'
}
$media = '^[.](mp3|m4a|mp4|aac|ogg|oga|opus|wav|flac|webm)$'
$utf8 = New-Object Text.UTF8Encoding($false)

function Send($c, [int]$code, [string]$type, [byte[]]$bytes, [string]$cache) {
  $c.Response.StatusCode = $code
  if ($type) { $c.Response.ContentType = $type }
  if ($cache) { $c.Response.Headers.Add('Cache-Control', $cache) }
  if ($bytes) { $c.Response.ContentLength64 = $bytes.Length; $c.Response.OutputStream.Write($bytes, 0, $bytes.Length) }
  $c.Response.Close()
}
function SendJson($c, $obj) {
  $j = ConvertTo-Json -InputObject $obj -Compress -Depth 5
  Send $c 200 'application/json; charset=utf-8' ($utf8.GetBytes($j)) 'no-store'
}
function ReadBody($c) {
  $sr = New-Object IO.StreamReader($c.Request.InputStream, [Text.Encoding]::UTF8)
  try { return $sr.ReadToEnd() } finally { $sr.Close() }
}
# full path of a file inside the Spellbench folder, or $null
function Inside([string]$rel) {
  if (-not $rel -or $rel.Contains('..') -or $rel.Contains(':')) { return $null }
  $p = [IO.Path]::GetFullPath((Join-Path $root $rel))
  if ($p.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { return $p }
  return $null
}

$l = New-Object Net.HttpListener
$l.Prefixes.Add("http://localhost:$port/")
try { $l.Start() } catch {
  Write-Host "Could not start: port $port is busy. Close other Spellbench Web windows and try again."
  Read-Host 'Press Enter to close'; exit 1
}
Start-Process "http://localhost:$port/spellbench.html"
Write-Host "Spellbench Web is running at http://localhost:$port/spellbench.html"
Write-Host "Backups go to $backupDir"
Write-Host 'Keep this window open while you play. Close it to stop.'

while ($l.IsListening) {
  $c = $l.GetContext()
  try {
    $rel = [Uri]::UnescapeDataString($c.Request.Url.AbsolutePath.TrimStart('/'))
    if (-not $rel) { $rel = 'spellbench.html' }
    $method = $c.Request.HttpMethod

    if ($rel -eq 'api/ping') { SendJson $c @{ spellbench = 5; backups = $true; cache = $true; ai = $true; music = $true; mats = $true }; continue }

    if ($rel -eq 'soundtrack/index.json') {
      $d = Join-Path $root 'soundtrack'; $list = @()
      if (Test-Path -LiteralPath $d) {
        $list = @(Get-ChildItem -LiteralPath $d -Recurse -File | Where-Object { $_.Extension.ToLower() -match $media } | Sort-Object Name |
          ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/') })
      }
      SendJson $c $list; continue
    }

    if ($rel -eq 'mats/index.json') {
      $d = Join-Path $root 'mats'; $list = @()
      if (Test-Path -LiteralPath $d) {
        $list = @(Get-ChildItem -LiteralPath $d -File | Where-Object { $_.Extension -match '^[.](jpe?g|png|webp)$' } | Sort-Object Name |
          ForEach-Object { $_.Name })
      }
      SendJson $c $list; continue
    }

    if ($rel -eq 'packs/index.json') {
      $d = Join-Path $root 'packs'; $list = @()
      if (Test-Path -LiteralPath $d) {
        $list = @(Get-ChildItem -LiteralPath $d -Recurse -File | Where-Object { $_.Extension -match '^[.](jpe?g|png|webp)$' } |
          ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/') })
      }
      SendJson $c $list; continue
    }

    if ($rel -eq 'api/backups' -and $method -eq 'GET') {
      $list = @()
      if (Test-Path -LiteralPath $backupDir) {
        $list = @(Get-ChildItem -LiteralPath $backupDir -Filter 'spellbench-*.json' -File | Sort-Object LastWriteTime -Descending |
          ForEach-Object { [pscustomobject]@{ name = $_.Name; size = $_.Length; time = $_.LastWriteTime.ToString('o') } })
      }
      SendJson $c $list; continue
    }

    if ($rel -eq 'api/backup' -and $method -eq 'POST') {
      $kind = $c.Request.QueryString['kind']
      if ($kind -notin @('auto', 'manual', 'before-restore')) { $kind = 'manual' }
      $body = ReadBody $c
      if (-not $body.StartsWith('{')) { Send $c 400 'text/plain' ($utf8.GetBytes('Not a Spellbench backup.')) $null; continue }
      New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
      $name = 'spellbench-' + (Get-Date).ToString('yyyy-MM-dd_HHmmss') + '-' + $kind + '.json'
      [IO.File]::WriteAllText((Join-Path $backupDir $name), $body, $utf8)
      Get-ChildItem -LiteralPath $backupDir -Filter 'spellbench-*-auto.json' -File | Sort-Object LastWriteTime -Descending |
        Select-Object -Skip $keepAuto | Remove-Item -Force -ErrorAction SilentlyContinue
      SendJson $c @{ ok = $true; name = $name }; continue
    }

    if ($rel -eq 'api/cache' -and $method -eq 'POST') {
      $req = (ReadBody $c) | ConvertFrom-Json
      $url = [string]$req.url; $path = [string]$req.path
      $dest = Inside $path
      if ($url -notmatch '^https://(cards|svgs)\.scryfall\.io/' -or -not $path.StartsWith('cache/') -or -not $dest) {
        Send $c 400 'text/plain' ($utf8.GetBytes('Not allowed.')) $null; continue
      }
      if (-not (Test-Path -LiteralPath $dest)) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
        $tmp = $dest + '.part'
        $wc = New-Object Net.WebClient
        $wc.Headers.Add('User-Agent', 'Spellbench/2.0 (personal card cache)')
        try { $wc.DownloadFile($url, $tmp); Move-Item -LiteralPath $tmp -Destination $dest -Force }
        catch { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; Send $c 502 'text/plain' ($utf8.GetBytes('Download failed.')) $null; continue }
        finally { $wc.Dispose() }
      }
      SendJson $c @{ ok = $true }; continue
    }

    if ($rel -eq 'api/ai' -and $method -eq 'POST') {
      # relay for the computer opponent's AI provider (only these three hosts)
      $req = (ReadBody $c) | ConvertFrom-Json
      $url = [string]$req.url
      if ($url -notmatch '^https://(api\.openai\.com|api\.x\.ai|generativelanguage\.googleapis\.com)/') {
        Send $c 400 'text/plain' ($utf8.GetBytes('Not allowed.')) $null; continue
      }
      $h = @{}
      if ($req.headers) { foreach ($pr in $req.headers.PSObject.Properties) { if ($pr.Name -ne 'Content-Type') { $h[$pr.Name] = [string]$pr.Value } } }
      $m = [string]$req.method; if (-not $m) { $m = 'GET' }
      try {
        if ($m -eq 'POST') {
          $r = Invoke-WebRequest -Uri $url -Method Post -Headers $h -ContentType 'application/json; charset=utf-8' -Body ($utf8.GetBytes([string]$req.body)) -UseBasicParsing -TimeoutSec 60
        } else {
          $r = Invoke-WebRequest -Uri $url -Method Get -Headers $h -UseBasicParsing -TimeoutSec 60
        }
        Send $c ([int]$r.StatusCode) 'application/json; charset=utf-8' ($utf8.GetBytes([string]$r.Content)) 'no-store'
      } catch {
        $code = 502; $txt = $_.Exception.Message
        if ($_.Exception.Response) {
          $code = [int]$_.Exception.Response.StatusCode
          try { $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream()); $txt = $sr.ReadToEnd() } catch {}
        }
        Send $c $code 'application/json; charset=utf-8' ($utf8.GetBytes($txt)) 'no-store'
      }
      continue
    }

    $p = Inside $rel
    if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) {
      $ext = [IO.Path]::GetExtension($p).ToLower()
      $cc = $null
      if ($rel.StartsWith('cache/')) { $cc = 'max-age=31536000' } elseif ($ext -eq '.html') { $cc = 'no-cache' }
      if ($ext -match $media) {
        # music: send the file in pieces when the browser asks for a byte range, so playback can start, loop and seek
        $fs = [IO.File]::OpenRead($p)
        try {
          $len = $fs.Length; $from = 0; $to = $len - 1; $code = 200
          $rg = $c.Request.Headers['Range']
          if ($rg -and $rg -match '^bytes=(\d*)-(\d*)$') {
            if ($matches[1] -ne '') { $from = [int64]$matches[1]; if ($matches[2] -ne '') { $to = [Math]::Min([int64]$matches[2], $len - 1) } }
            elseif ($matches[2] -ne '') { $from = [Math]::Max(0, $len - [int64]$matches[2]) }
            if ($from -gt $to) { $c.Response.StatusCode = 416; $c.Response.Headers.Add('Content-Range', "bytes */$len"); $c.Response.Close(); continue }
            $code = 206
          }
          $c.Response.StatusCode = $code
          $c.Response.ContentType = $types[$ext]
          $c.Response.Headers.Add('Accept-Ranges', 'bytes')
          if ($code -eq 206) { $c.Response.Headers.Add('Content-Range', "bytes $from-$to/$len") }
          $n = $to - $from + 1
          $c.Response.ContentLength64 = $n
          $fs.Seek($from, 'Begin') | Out-Null
          $buf = New-Object byte[] 65536
          while ($n -gt 0) { $r = $fs.Read($buf, 0, [Math]::Min($buf.Length, $n)); if ($r -le 0) { break }; $c.Response.OutputStream.Write($buf, 0, $r); $n -= $r }
        } catch {} finally { $fs.Close(); try { $c.Response.Close() } catch {} }
        continue
      }
      Send $c 200 $types[$ext] ([IO.File]::ReadAllBytes($p)) $cc
    } else {
      Send $c 404 $null $null $null
    }
  } catch {
    try { Send $c 500 'text/plain' ($utf8.GetBytes($_.Exception.Message)) $null } catch {}
  }
}
