// SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json;
using System.Runtime.InteropServices;

[assembly: System.Runtime.CompilerServices.InternalsVisibleTo("TunnelOne.Tests")]

namespace TunnelOne.Core;

public sealed record DesktopRelease(Version Version, bool Prerelease, string Arch)
{
    public const string Releases = "https://github.com/remixjc/TunnelOne/releases";
    public string Page => $"{Releases}/tag/v{Version}";
    private static readonly HttpClient Client = new(new HttpClientHandler
    {
        UseCookies = false, AllowAutoRedirect = false
    }) { Timeout = TimeSpan.FromSeconds(15), MaxResponseContentBufferSize = 4 * 1024 * 1024 };

    private const string Feed = "https://api.github.com/repos/remixjc/TunnelOne/releases?per_page=30";
    public enum Route { GitHub, Proxy }
    public sealed record CheckResult(DesktopRelease? Release, Route Source, Route? Download);
    private static string Via(Route route, string url) => route == Route.GitHub ? url : $"https://gh-proxy.com/{url}";
    public string Installer(Route route) => Via(route, $"{Releases}/download/v{Version}/TunnelOne-{Version}-windows-{Arch}-setup.exe");

    public static Task<CheckResult> CheckAsync(Version current)
    {
        var arch = RuntimeInformation.ProcessArchitecture switch
        {
            Architecture.Arm64 => "arm64",
            Architecture.X64 => "x64",
            _ => throw new PlatformNotSupportedException()
        };
        return CheckAsync(current, arch, Client);
    }

    internal static async Task<CheckResult> CheckAsync(Version current, string arch, HttpClient client)
    {
        foreach (var source in Enum.GetValues<Route>())
        {
            DesktopRelease? release;
            try
            {
                using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(source == Route.GitHub ? 5 : 10));
                using var request = new HttpRequestMessage(HttpMethod.Get, Via(source, Feed));
                request.Headers.UserAgent.ParseAdd("TunnelOne");
                request.Headers.Accept.ParseAdd("application/vnd.github+json");
                using var response = await client.SendAsync(request, timeout.Token);
                if (response.StatusCode != System.Net.HttpStatusCode.OK) continue;
                release = FindUpdate(await response.Content.ReadAsStringAsync(timeout.Token), current, arch);
            }
            catch (Exception e) when (e is HttpRequestException or OperationCanceledException or JsonException
                                          or InvalidDataException or InvalidOperationException or KeyNotFoundException)
            {
                continue;
            }
            var download = release == null ? null : await release.ProbeAsync(client);
            return new(release, source, download);
        }
        throw new InvalidDataException("No usable release feed.");
    }

    private async Task<Route?> ProbeAsync(HttpClient client)
    {
        foreach (var route in Enum.GetValues<Route>())
        {
            try
            {
                using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(4));
                using var response = await HeadAsync(new Uri(Installer(route)));
                if (route == Route.GitHub && (int)response.StatusCode is 301 or 302 or 307 or 308 &&
                    response.Headers.Location is { IsAbsoluteUri: true, Scheme: "https", Host: "release-assets.githubusercontent.com" } cdn)
                {
                    using var asset = await HeadAsync(cdn);
                    if (IsInstaller(asset)) return route;
                }
                else if (IsInstaller(response)) return route;

                async Task<HttpResponseMessage> HeadAsync(Uri url)
                {
                    using var request = new HttpRequestMessage(HttpMethod.Head, url);
                    request.Headers.UserAgent.ParseAdd("TunnelOne");
                    return await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token);
                }
            }
            catch (Exception e) when (e is HttpRequestException or OperationCanceledException) { }
        }
        return null;

        static bool IsInstaller(HttpResponseMessage response) =>
            response.StatusCode == System.Net.HttpStatusCode.OK && response.Content.Headers.ContentLength > 0 &&
            response.Content.Headers.ContentType?.MediaType is "application/octet-stream" or "application/x-msdownload";
    }

    public static DesktopRelease? FindUpdate(string json, Version current, string arch)
    {
        using var feed = JsonDocument.Parse(json);
        DesktopRelease? latest = null;
        foreach (var release in feed.RootElement.EnumerateArray())
        {
            var tag = release.GetProperty("tag_name").GetString();
            if (release.GetProperty("draft").GetBoolean() || tag is not ['v', ..] ||
                !Version.TryParse(tag[1..], out var version) || version.Build < 0 ||
                version.Revision >= 0 || tag != $"v{version}") continue;
            var filename = $"TunnelOne-{version}-windows-{arch}-setup.exe";
            if (!release.GetProperty("assets").EnumerateArray().Any(asset =>
                    asset.GetProperty("name").GetString() == filename &&
                    asset.GetProperty("state").GetString() == "uploaded")) continue;
            if (latest == null || version > latest.Version)
                latest = new(version, release.GetProperty("prerelease").GetBoolean(), arch);
        }
        if (latest == null) throw new InvalidDataException("No compatible Windows release.");
        return latest.Version > new Version(current.ToString(3)) ? latest : null;
    }
}
