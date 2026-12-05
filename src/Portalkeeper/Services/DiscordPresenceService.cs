using System;
using DiscordRPC;

namespace Portalkeeper.Services;

/// <summary>
/// Local Discord IPC Rich Presence. No account or game credentials are sent;
/// only the launcher/game activity shown to Discord friends.
/// </summary>
public sealed class DiscordPresenceService : IDisposable
{
    private readonly object _sync = new();
    private DiscordRpcClient? _client;
    private string _applicationId = string.Empty;
    private string _largeImageKey = string.Empty;
    private string _lastState = string.Empty;
    private bool _enabled;
    private DateTime _startedAt = DateTime.UtcNow;

    public bool IsConnected
    {
        get
        {
            lock (_sync)
                return _client?.IsInitialized == true;
        }
    }

    public void Configure(string applicationId, string largeImageKey, bool enabled)
    {
        lock (_sync)
        {
            if (_enabled == enabled &&
                _applicationId.Equals(applicationId, StringComparison.Ordinal) &&
                _largeImageKey.Equals(largeImageKey, StringComparison.Ordinal))
                return;

            DisposeClient();
            _enabled = enabled;
            _applicationId = applicationId.Trim();
            _largeImageKey = largeImageKey.Trim();
            _lastState = string.Empty;
            _startedAt = DateTime.UtcNow;

            if (!_enabled || _applicationId.Length == 0)
                return;

            try
            {
                var client = new DiscordRpcClient(_applicationId)
                {
                    SkipIdenticalPresence = true
                };
                client.OnReady += (_, _) =>
                {
                    lock (_sync)
                        ApplyCurrentPresence();
                };
                client.Initialize();
                _client = client;
            }
            catch
            {
                _client = null;
            }
        }
    }

    public void SetActivity(string state, bool gameRunning = false)
    {
        lock (_sync)
        {
            if (!_enabled || _client is null || string.IsNullOrWhiteSpace(state))
                return;
            if (gameRunning && !_lastState.Equals(state, StringComparison.Ordinal))
                _startedAt = DateTime.UtcNow;
            _lastState = state;
            ApplyCurrentPresence();
        }
    }

    private void ApplyCurrentPresence()
    {
        if (_client is null || !_enabled || _lastState.Length == 0)
            return;

        try
        {
            var presence = new RichPresence
            {
                Details = "Wrath of the Lich King • 3.3.5a",
                State = _lastState,
                Timestamps = new Timestamps(_startedAt),
                Buttons = new[]
                {
                    new DiscordRPC.Button
                    {
                        Label = "Play AniWoW",
                        Url = "https://wow.nyania.eu:8444/"
                    }
                }
            };
            if (_largeImageKey.Length > 0)
            {
                presence.Assets = new Assets
                {
                    LargeImageKey = _largeImageKey,
                    LargeImageText = "AniWoW • Five-player WotLK"
                };
            }
            _client.SetPresence(presence);
        }
        catch
        {
            // Discord may be closed, restarting, or reject an asset key. Presence
            // must never interfere with launching the game.
        }
    }

    private void DisposeClient()
    {
        try
        {
            _client?.ClearPresence();
            _client?.Dispose();
        }
        catch
        {
            // Discord cleanup is best effort.
        }
        _client = null;
    }

    public void Dispose()
    {
        lock (_sync)
        {
            DisposeClient();
            _enabled = false;
        }
    }
}
