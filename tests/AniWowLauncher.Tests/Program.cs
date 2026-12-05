using System.IO.Compression;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using Portalkeeper.Services;

var root = Path.Combine(Path.GetTempPath(), "aniwow-launcher-tests-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(root);

try
{
    await TestResumableClientInstallAsync(root);
    await TestZipTraversalIsRejectedAsync(root);
    TestRealmArchiveMetadata();
    TestOneClickLoginArguments();
    await TestLauncherUpdateManifestAsync();
    TestLauncherDirectoryReplacement(root);
    TestDiscordPresenceUnavailableIsNonFatal();
    Console.WriteLine("AniWowLauncher tests passed.");
    return 0;
}
finally
{
    try { Directory.Delete(root, true); }
    catch { }
}

static async Task TestResumableClientInstallAsync(string root)
{
    var clientDirectory = Path.Combine(root, "download-install");
    Directory.CreateDirectory(clientDirectory);

    var payload = CreateClientArchive();
    var partial = Path.Combine(clientDirectory, "client.zip.part");
    await File.WriteAllBytesAsync(partial, payload[..Math.Min(11, payload.Length)]);

    var service = new ClientDistributionService(new HttpClient(new RangeHandler(payload)));
    var result = await service.InstallAsync(
        "https://downloads.example.test/client.zip",
        clientDirectory,
        payload.Length,
        Convert.ToHexString(SHA256.HashData(payload)).ToLowerInvariant());

    Assert(File.Exists(Path.Combine(result.ClientPath, "Wow.exe")), "Extracted Wow.exe was not found.");
    Assert(!File.Exists(partial), "Verified partial archive was not cleaned up.");
    Assert(!File.Exists(Path.Combine(clientDirectory, "client.zip")), "Verified archive was not cleaned up after extraction.");
}

static async Task TestZipTraversalIsRejectedAsync(string root)
{
    var clientDirectory = Path.Combine(root, "unsafe-install");
    Directory.CreateDirectory(clientDirectory);
    var payload = CreateArchive(("../../escaped.txt", "nope"));
    var service = new ClientDistributionService(new HttpClient(new FixedHandler(payload)));
    try
    {
        await service.InstallAsync(
            "https://downloads.example.test/unsafe.zip",
            clientDirectory,
            payload.Length,
            Convert.ToHexString(SHA256.HashData(payload)).ToLowerInvariant());
        throw new Exception("Unsafe archive path was accepted.");
    }
    catch (InvalidDataException)
    {
        Assert(!File.Exists(Path.Combine(root, "escaped.txt")), "Unsafe archive escaped its install root.");
    }
}

static void TestRealmArchiveMetadata()
{
    const string config = """
        [Config]
        SchemaVersion=1
        [Realm]
        Name=AniWoW
        WebsiteURL=https://wow.nyania.eu:8444/
        [Connection]
        Address=wow.nyania.eu
        AuthPort=3724
        WorldPort=8085
        [Client]
        Version=3.3.5a
        Build=12340
        Executable=Wow.exe
        [Portalkeeper]
        MinimumVersion=1.0.0
        [Services]
        ClientArchiveURL=https://wow.nyania.eu:8444/downloads/client.zip
        ClientArchiveSHA256=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        ClientArchiveBytes=12345
        DiscordApplicationId=123456789012345678
        DiscordLargeImageKey=aniwow
        """;

    var realm = new RealmConfigurationService().Parse(config, "1.0.0");
    Assert(realm.ClientArchiveBytes == 12345, "Client archive size was not parsed.");
    Assert(realm.ClientArchiveUrl.EndsWith("/client.zip", StringComparison.Ordinal), "Client archive URL was not parsed.");
    Assert(realm.DiscordApplicationId == "123456789012345678", "Discord application ID was not parsed.");
    Assert(realm.DiscordLargeImageKey == "aniwow", "Discord image key was not parsed.");
}

static void TestOneClickLoginArguments()
{
    var startInfo = new System.Diagnostics.ProcessStartInfo("Wow.exe");
    RealmLaunchService.AddLoginArguments(
        startInfo,
        new LoginCredentials("aniani", "synthetic-password"));

    Assert(
        startInfo.ArgumentList.SequenceEqual(
            new[] { "-login", "aniani", "-password", "synthetic-password" }),
        "One-click login did not produce the supported WoW arguments.");
}

static async Task TestLauncherUpdateManifestAsync()
{
    const string manifest = """
        {
          "name": "AniWoW Launcher",
          "version": "2.2.0",
          "sha256": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
          "launcherFile": "AniWoW-Launcher.zip"
        }
        """;
    var updater = new LauncherUpdateService(new HttpClient(new FixedHandler(
        System.Text.Encoding.UTF8.GetBytes(manifest))));
    var release = await updater.CheckAsync("2.1.0");
    Assert(release is not null, "Newer launcher manifest was not detected.");
    var available = release!;
    Assert(available.Version == "2.2.0", "Newer launcher manifest version was not parsed.");
    Assert(available.PackageUri.AbsolutePath.EndsWith("/downloads/AniWoW-Launcher.zip", StringComparison.Ordinal),
        "Launcher package URL was not resolved beside the manifest.");
    Assert(await updater.CheckAsync("2.2.0") is null, "Current launcher was offered as an update.");
}

static void TestLauncherDirectoryReplacement(string root)
{
    var install = Path.Combine(root, "launcher-install");
    var staged = Path.Combine(root, "launcher-staged");
    Directory.CreateDirectory(install);
    Directory.CreateDirectory(staged);
    File.WriteAllText(Path.Combine(install, "AniWowLauncher"), "old");
    File.WriteAllText(Path.Combine(staged, "AniWowLauncher"), "new");

    string? launchedDirectory = null;
    LauncherUpdater.ApplyStagedUpdate(
        install,
        staged,
        "AniWowLauncher",
        (directory, _) => launchedDirectory = directory);

    Assert(File.ReadAllText(Path.Combine(install, "AniWowLauncher")) == "new",
        "Staged launcher files were not installed.");
    Assert(launchedDirectory == install, "Updated launcher was not started from the install directory.");
    Assert(Directory.EnumerateDirectories(root, ".launcher-install.aniwow-backup-*").Any(),
        "Previous launcher directory was not preserved for recovery.");
}

static void TestDiscordPresenceUnavailableIsNonFatal()
{
    using var presence = new DiscordPresenceService();
    presence.Configure("123456789012345678", "aniwow", true);
    presence.SetActivity("Ready to play");
    presence.Configure("", "", false);
}

static byte[] CreateClientArchive()
{
    return CreateArchive(
        ("AniWoW-3.3.5a/Wow.exe", "MZ-AniWoW-fixture"),
        ("AniWoW-3.3.5a/Data/enUS/realmlist.wtf", "set realmlist wow.nyania.eu"));
}

static byte[] CreateArchive(params (string Name, string Contents)[] entries)
{
    using var stream = new MemoryStream();
    using (var archive = new ZipArchive(stream, ZipArchiveMode.Create, true))
    {
        foreach (var (name, contents) in entries)
        {
            var entry = archive.CreateEntry(name);
            using var writer = new StreamWriter(entry.Open());
            writer.Write(contents);
        }
    }
    return stream.ToArray();
}

static void Assert(bool condition, string message)
{
    if (!condition)
        throw new Exception(message);
}

sealed class RangeHandler(byte[] payload) : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        var start = request.Headers.Range?.Ranges.Single().From ?? 0;
        var body = payload[(int)start..];
        var response = new HttpResponseMessage(
            start > 0 ? HttpStatusCode.PartialContent : HttpStatusCode.OK)
        {
            Content = new ByteArrayContent(body)
        };
        response.Content.Headers.ContentLength = body.Length;
        if (start > 0)
            response.Content.Headers.ContentRange =
                new ContentRangeHeaderValue(start, payload.Length - 1, payload.Length);
        return Task.FromResult(response);
    }
}

sealed class FixedHandler(byte[] payload) : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        var response = new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new ByteArrayContent(payload)
        };
        response.Content.Headers.ContentLength = payload.Length;
        return Task.FromResult(response);
    }
}
