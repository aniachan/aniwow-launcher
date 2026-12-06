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
    TestReleaseEndpointsUseCurrentRepository();
    TestLauncherDirectoryReplacement(root);
    TestDiscordPresenceUnavailableIsNonFatal();
    TestContentSettingsDefaults(root);
    await TestProjectReforgedRemovalRestoresOriginalsAsync(root);
    TestProjectReforgedExecutablePatchVerification(root);
    await TestProjectReforgedBuiltInGluePatchAsync(root);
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
        [Addon.dbm]
        Name=Deadly Boss Mods
        Requirement=Optional
        SourceType=HTTP
        SourceURL=https://downloads.example.test/dbm.zip
        InstallDirectory=DBM-Core
        SHA256=c98d638239ce4cf84c544bea217abc8a5f027d00beb76e92801f9696ec932a27
        Version=11.0.0
        """;

    var realm = new RealmConfigurationService().Parse(config, "1.0.0");
    Assert(realm.ClientArchiveBytes == 12345, "Client archive size was not parsed.");
    Assert(realm.ClientArchiveUrl.EndsWith("/client.zip", StringComparison.Ordinal), "Client archive URL was not parsed.");
    Assert(realm.DiscordApplicationId == "123456789012345678", "Discord application ID was not parsed.");
    Assert(realm.DiscordLargeImageKey == "aniwow", "Discord image key was not parsed.");
    var dbm = realm.Addons.Single(addon => addon.Id == "dbm");
    Assert(dbm.Sha256 == "c98d638239ce4cf84c544bea217abc8a5f027d00beb76e92801f9696ec932a27",
        "Addon SHA-256 was not parsed.");
    Assert(dbm.Version == "11.0.0", "Addon version was not parsed.");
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

    const string platformManifest = """
        {
          "version": "2.6.1",
          "sha256": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
          "launcherFile": "AniWoW-Launcher.zip",
          "launcherFiles": {
            "linux-x64": {
              "file": "AniWoW-Launcher-linux-x64.zip",
              "sha256": "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"
            }
          }
        }
        """;
    var platformUpdater = new LauncherUpdateService(new HttpClient(new FixedHandler(
        System.Text.Encoding.UTF8.GetBytes(platformManifest))));
    var platformRelease = await platformUpdater.CheckAsync("2.6.0");
    Assert(platformRelease is not null, "Platform launcher manifest was not detected.");
    Assert(platformRelease!.FileName == "AniWoW-Launcher-linux-x64.zip",
        "Linux launcher update did not select the Linux package.");
    Assert(platformRelease.Sha256 == new string('b', 64),
        "Linux launcher update did not use the platform SHA-256.");
}

static void TestReleaseEndpointsUseCurrentRepository()
{
    Assert(
        PortalkeeperReleaseService.LatestReleaseEndpoint ==
            "https://api.github.com/repos/aniachan/aniwow-launcher/releases/latest",
        "The release check does not use the current launcher repository.");
    Assert(
        PortalkeeperReleaseService.ReleaseUri("v2.8.1")?.ToString() ==
            "https://github.com/aniachan/aniwow-launcher/releases/tag/v2.8.1",
        "Release links do not use the current launcher repository.");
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

static void TestContentSettingsDefaults(string root)
{
    var settings = new SettingsService(Path.Combine(root, "settings", "defaults.json")).Load();
    Assert(settings.ProjectReforgedEnabled, "Project Reforged should default on.");
    Assert(settings.DbmAddonEnabled, "DBM should default on.");
    Assert(settings.MapsterAddonEnabled, "Mapster should default on.");
    Assert(settings.BagnonAddonEnabled, "Bagnon should default on.");
    Assert(settings.AtlasLootAddonEnabled, "AtlasLoot should default on.");
}

static async Task TestProjectReforgedRemovalRestoresOriginalsAsync(string root)
{
    var client = Path.Combine(root, "project-reforged-removal");
    var stateDirectory = Path.Combine(client, ".portalkeeper", "project-reforged");
    var originals = Path.Combine(client, ".portalkeeper", "backups", "project-reforged", "originals");
    Directory.CreateDirectory(stateDirectory);
    Directory.CreateDirectory(Path.Combine(originals, "Data", "patch-5.MPQ"));
    Directory.CreateDirectory(Path.Combine(client, "Data", "patch-5.MPQ"));

    await File.WriteAllTextAsync(Path.Combine(stateDirectory, "state.json"), """
        {
          "Version": "1.6.2",
          "WowPatched": false,
          "Files": ["d3d9.dll"],
          "FileHashes": {
            "d3d9.dll": "f82d4e8f48ecf0d23c4bb2b989cdd1f5136476f596b21ed43e146f9a92be9b9b"
          },
          "Directories": ["Data/patch-5.MPQ"]
        }
        """);
    await File.WriteAllTextAsync(Path.Combine(client, "d3d9.dll"), "managed-dxvk");
    await File.WriteAllTextAsync(Path.Combine(originals, "d3d9.dll"), "original-d3d9");
    await File.WriteAllTextAsync(
        Path.Combine(client, "Data", "patch-5.MPQ", "managed.bls"), "managed-shaders");
    await File.WriteAllTextAsync(
        Path.Combine(originals, "Data", "patch-5.MPQ", "original.bls"), "original-shaders");

    await new ProjectReforgedInstallerService().RemoveAsync(client);

    Assert(await File.ReadAllTextAsync(Path.Combine(client, "d3d9.dll")) == "original-d3d9",
        "Project Reforged removal did not restore the original managed file.");
    Assert(File.Exists(Path.Combine(client, "Data", "patch-5.MPQ", "original.bls")),
        "Project Reforged removal did not restore the original shader directory.");
    Assert(!File.Exists(Path.Combine(client, "Data", "patch-5.MPQ", "managed.bls")),
        "Project Reforged removal retained the managed shader directory.");
    Assert(!Directory.Exists(stateDirectory),
        "Project Reforged state directory was not cleared after removal.");
    Assert(Directory.EnumerateDirectories(
            Path.Combine(client, ".portalkeeper", "backups", "project-reforged"),
            "removed-*").Any(),
        "Project Reforged removal did not retain a recovery copy.");
}

static void TestProjectReforgedExecutablePatchVerification(string root)
{
    var client = Path.Combine(root, "project-reforged-executable");
    var stateDirectory = Path.Combine(client, ".portalkeeper", "project-reforged");
    var dataDirectory = Path.Combine(client, "Data");
    Directory.CreateDirectory(stateDirectory);
    Directory.CreateDirectory(dataDirectory);
    var executable = Path.Combine(client, "Wow.exe");
    var bytes = new byte[0x416000];
    File.WriteAllBytes(executable, bytes);
    foreach (var (name, length) in new[]
             {
                 ("patch-A.mpq", 2741796115L),
                 ("patch-B.mpq", 2040887040L),
                 ("patch-C.mpq", 2507501439L),
                 ("patch-D.mpq", 3320209984L),
                 ("patch-E.mpq", 2165242300L),
                 ("patch-G.mpq", 3389940975L),
                 ("patch-I.mpq", 433079988L),
                 ("patch-M.mpq", 2892452324L),
                 ("patch-N.mpq", 4157956L),
                 ("patch-P.mpq", 84762646L),
                 ("patch-S.mpq", 412728257L),
                 ("patch-U.mpq", 34909503L)
             })
    {
        using var file = File.Create(Path.Combine(dataDirectory, name));
        file.SetLength(length);
    }

    var service = new ProjectReforgedInstallerService();
    WriteState(wowPatched: true);
    Assert(!service.IsInstalled(client),
        "Project Reforged reported installed with WowPatched=true for a stock executable.");
    using (var state = System.Text.Json.JsonDocument.Parse(
               File.ReadAllText(Path.Combine(stateDirectory, "state.json"))))
    {
        Assert(!state.RootElement.GetProperty("WowPatched").GetBoolean(),
            "The stale WowPatched flag was not cleared.");
    }

    Patch(new[] { 0x1F41BF }, new byte[] { 0xEB });
    Patch(new[] { 0x415A27 }, new byte[] { 0xB0, 0x03, 0x5E, 0xC9, 0xC3 });
    Patch(new[] { 0x415A3F }, new byte[] { 0x03 });
    Patch(new[] { 0x415A95 }, new byte[] { 0x03 });
    Patch(new[] { 0x415B46 }, new byte[] { 0xEB });
    Patch(new[] { 0x415B5F }, new byte[] { 0xB8, 0x03, 0x00, 0x00, 0x00, 0xEB, 0xED });
    File.WriteAllBytes(executable, bytes);
    WriteState(wowPatched: true);

    Assert(service.IsInstalled(client),
        "Project Reforged rejected a genuinely patched synthetic installation.");
    Assert(ProjectReforgedInstallerService.IsWowExecutablePatched(client),
        "A genuinely patched synthetic executable was rejected.");
    Assert(service.IsInstalled(client),
        "A genuinely patched synthetic executable did not retain WowPatched=true.");

    void WriteState(bool wowPatched)
    {
        File.WriteAllText(Path.Combine(stateDirectory, "state.json"),
            $$"""
            {
              "Version": "1.6.2",
              "WowPatched": {{(wowPatched ? "true" : "false")}},
              "Files": [],
              "FileHashes": {},
              "Directories": []
            }
            """);
    }

    void Patch(int[] offsets, byte[] replacement)
    {
        foreach (var offset in offsets)
            replacement.CopyTo(bytes, offset);
    }
}

static async Task TestProjectReforgedBuiltInGluePatchAsync(string root)
{
    var client = Path.Combine(root, "project-reforged-builtin-glue");
    var stateDirectory = Path.Combine(client, ".portalkeeper", "project-reforged");
    Directory.CreateDirectory(stateDirectory);
    var executable = Path.Combine(client, "Wow.exe");
    var bytes = new byte[0x416000];

    SetBytes(0x1F41BF, new byte[] { 0x74 });
    SetBytes(0x415A27, new byte[] { 0x5E, 0x8B, 0xE5, 0x5D, 0xC3 });
    SetBytes(0x415A3F, new byte[] { 0x01 });
    SetBytes(0x415A95, new byte[] { 0x01 });
    SetBytes(0x415B46, new byte[] { 0x7F });
    SetBytes(0x415B5F, new byte[] { 0x83, 0xC0, 0x03, 0x5E, 0x8B, 0xE5, 0x5D });
    var originalBytes = (byte[])bytes.Clone();
    File.WriteAllBytes(executable, bytes);

    Assert(!ProjectReforgedInstallerService.IsWowExecutablePatched(client),
        "A stock executable was reported as GlueXML patched.");
    ProjectReforgedInstallerService.ApplyGlueXmlPatch(client);
    Assert(ProjectReforgedInstallerService.IsWowExecutablePatched(client),
        "The built-in GlueXML patch did not produce the expected executable mutations.");

    File.WriteAllText(
        Path.Combine(stateDirectory, "state.json"),
        """
        {
          "Version": "1.6.2",
          "WowPatched": true,
          "WowPatchMode": "builtin-gluexml",
          "Files": [],
          "FileHashes": {},
          "Directories": []
        }
        """);
    await new ProjectReforgedInstallerService().RemoveAsync(client);
    Assert(File.ReadAllBytes(executable).SequenceEqual(originalBytes),
        "Removal did not restore the stock executable after the built-in GlueXML patch.");
    Assert(!Directory.Exists(stateDirectory),
        "Built-in GlueXML removal did not clear the Project Reforged state.");

    bytes[0x415A3F] = 0x02;
    File.WriteAllBytes(executable, bytes);
    try
    {
        ProjectReforgedInstallerService.ApplyGlueXmlPatch(client);
        throw new Exception("The built-in GlueXML patch accepted unexpected executable bytes.");
    }
    catch (InvalidDataException)
    {
        Assert(File.ReadAllBytes(executable)[0x1F41BF] == 0x74,
            "The built-in GlueXML patch changed Wow.exe before validating every mutation.");
    }

    void SetBytes(int offset, byte[] replacement) =>
        replacement.CopyTo(bytes, offset);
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
