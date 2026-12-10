using System.Text.Json.Serialization;

namespace Deck.Core;

[JsonPolymorphic(TypeDiscriminatorPropertyName = "t")]
[JsonDerivedType(typeof(Hello), "hello")]
[JsonDerivedType(typeof(Pair), "pair")]
[JsonDerivedType(typeof(Launch), "launch")]
[JsonDerivedType(typeof(WindowCmd), "window")]
[JsonDerivedType(typeof(Keys), "keys")]
[JsonDerivedType(typeof(Media), "media")]
[JsonDerivedType(typeof(VolumeCmd), "volume")]
[JsonDerivedType(typeof(IconGet), "icon_get")]
[JsonDerivedType(typeof(MouseCmd), "mouse")]
[JsonDerivedType(typeof(AppsGet), "apps_get")]
[JsonDerivedType(typeof(StatsSub), "stats_sub")]
[JsonDerivedType(typeof(SystemSub), "system_sub")]
[JsonDerivedType(typeof(SystemCmd), "system_set")]
[JsonDerivedType(typeof(SystemState), "system_state")]
[JsonDerivedType(typeof(BudsSub), "buds_sub")]
[JsonDerivedType(typeof(BudsCmd), "buds_set")]
[JsonDerivedType(typeof(BudsState), "buds_state")]
[JsonDerivedType(typeof(Ping), "ping")]
[JsonDerivedType(typeof(Pong), "pong")]
[JsonDerivedType(typeof(Welcome), "welcome")]
[JsonDerivedType(typeof(Denied), "denied")]
[JsonDerivedType(typeof(Windows), "windows")]
[JsonDerivedType(typeof(Apps), "apps")]
[JsonDerivedType(typeof(Icon), "icon")]
[JsonDerivedType(typeof(VolumeState), "volume_state")]
[JsonDerivedType(typeof(Game), "game")]
[JsonDerivedType(typeof(Stats), "stats")]
[JsonDerivedType(typeof(StatsHistory), "stats_history")]
[JsonDerivedType(typeof(SystemStats), "system")]
[JsonDerivedType(typeof(Error), "error")]
[JsonDerivedType(typeof(CommandsGet), "commands_get")]
[JsonDerivedType(typeof(Commands), "commands")]
[JsonDerivedType(typeof(Workflow), "workflow")]
[JsonDerivedType(typeof(MediaState), "media_state")]
[JsonDerivedType(typeof(MediaSeek), "media_seek")]
[JsonDerivedType(typeof(WidgetSub), "widget_sub")]
[JsonDerivedType(typeof(TodoTick), "todo_tick")]
[JsonDerivedType(typeof(ClaudeState), "claude")]
[JsonDerivedType(typeof(ClaudeStart), "claude_start")]
[JsonDerivedType(typeof(ClaudeDelete), "claude_delete")]
[JsonDerivedType(typeof(ClaudeSwitch), "claude_switch")]
[JsonDerivedType(typeof(GitHubState), "github")]
[JsonDerivedType(typeof(RepoOpen), "repo_open")]
[JsonDerivedType(typeof(AiLimits), "ai_limits")]
[JsonDerivedType(typeof(Batteries), "batteries")]
[JsonDerivedType(typeof(TodoState), "todo")]
public abstract record Msg;

// Phone → laptop
public sealed record Hello(int V, string Device, string? Token = null) : Msg;
/// <summary>Every few seconds from the phone; the laptop answers with <see cref="Pong"/>, so both sides can tell a silent dead link from a quiet one.</summary>
public sealed record Ping : Msg;
public sealed record Pong : Msg;
public sealed record Pair(string Code, string Device) : Msg;
public sealed record Launch(string Id) : Msg;
public sealed record WindowCmd(long Hwnd, string Op, [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] int? Tab = null) : Msg; // toggle | front | minimise | close | a snap; Tab: a terminal's tab
public sealed record Keys(string Combo) : Msg;
public sealed record Media(string Op) : Msg;                         // playpause | next | prev | stop
public sealed record VolumeCmd(string Op, double? Level = null) : Msg; // up | down | mute | set; Level 0..1
public sealed record IconGet(string Key) : Msg;
public sealed record AppsGet : Msg;
public sealed record MouseCmd(string Op, int Dx = 0, int Dy = 0) : Msg; // move | scroll | zoom | left | right | down | up | switch | switch_end | switch_cancel
public sealed record StatsSub(bool On) : Msg;
public sealed record MediaSeek(double Position) : Msg;              // seconds

// Laptop → phone
public sealed record Welcome(int V, string Laptop, string Token) : Msg;
public sealed record Denied(string Reason) : Msg;                     // pair | token | version
public sealed record Windows(IReadOnlyList<WinItem> Items) : Msg;
public sealed record Apps(IReadOnlyList<AppItem> Items) : Msg;
public sealed record Icon(string Key, string Png) : Msg;
public sealed record VolumeState(double Level, bool Muted) : Msg;
public sealed record Game(string State, string Name, int Pid) : Msg;  // started | ended
public sealed record Stats(double Cpu, double? Gpu, double? CpuTemp, double? GpuTemp, long RamUsed, long RamTotal, double Down, double Up, double? Fps) : Msg;
/// <summary>The last minute of stats, oldest first, for a phone that has just asked for them.</summary>
public sealed record StatsHistory(IReadOnlyList<Stats> Items) : Msg;
public sealed record Error(string Message) : Msg;
public sealed record MediaState(string State, string Title, string Artist, string App, double Position, double Duration, bool CanSeek, string? Art = null) : Msg; // playing | paused | stopped

public sealed record WinItem(long Hwnd, string Title, string Exe, string Icon, bool Active, bool Minimised, [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] int? Tab = null); // Tab: which of a terminal's tabs, else null
public sealed record AppItem(string Id, string Name, string Icon);
