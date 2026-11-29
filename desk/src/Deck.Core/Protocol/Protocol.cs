using System.Text.Json;

namespace Deck.Core;

public sealed class ProtocolException(string message, Exception? inner = null) : Exception(message, inner);

public static class Protocol
{
    public const int Version = 1;

    static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        AllowOutOfOrderMetadataProperties = true,
        RespectNullableAnnotations = true,
        RespectRequiredConstructorParameters = true,
    };

    public static Msg Parse(string line)
    {
        try { return JsonSerializer.Deserialize<Msg>(line, Options) ?? throw new ProtocolException("Empty message."); }
        catch (JsonException e) { throw new ProtocolException(e.Message, e); }
        catch (NotSupportedException e) { throw new ProtocolException(e.Message, e); } // unknown or missing "t"
    }

    public static string Serialize(Msg msg) => JsonSerializer.Serialize(msg, Options);
}
