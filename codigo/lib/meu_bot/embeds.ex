defmodule MeuBot.Embeds do
  @moduledoc "Formata respostas para o Discord e limita o tamanho do texto exibido."

  alias Nostrum.Struct.Embed
  alias Nostrum.Struct.Embed.Footer

  @type result :: {:ok | :warning | :error, String.t(), String.t()}

  @colors %{ok: 0x50C878, warning: 0xF2B134, error: 0xE25555}
  @footer "GHOST · Cyber Intelligence System"
  @sources %{
    "!briefing" => "Hacker News Search",
    "!hash" => "CIRCL Hashlookup",
    "!dns" => "Google Public DNS",
    "!audit" => "npm Registry + OSV",
    "!case" => "caderno local (JSON)"
  }
  @markdown ~r/[\\\x60*_{}\[\]()<>#+!|~]/u

  @spec render(result(), String.t() | nil) :: Embed.t()
  def render({level, title, description}, command \\ nil) do
    %Embed{
      color: Map.fetch!(@colors, level),
      title: limit(title, 256),
      description: limit(description, 4_000),
      footer: %Footer{text: footer(Map.get(@sources, command))}
    }
  end

  defp footer(nil), do: @footer
  defp footer(source), do: @footer <> " · Fonte: " <> source

  def plain(value, max_bytes \\ 360) do
    value
    |> String.replace(~r/[\x00-\x1f\x7f]+/u, " ")
    |> then(&Regex.replace(@markdown, &1, fn char -> "\\" <> char end))
    |> limit(max_bytes)
  end

  def public_url(value) when is_binary(value) and byte_size(value) <= 400 do
    with false <- Regex.match?(~r/[\s<>\x00-\x1f\x7f]/u, value),
         {:ok, %URI{scheme: scheme, host: host, userinfo: nil}}
         when scheme in ["http", "https"] and is_binary(host) and host != "" <- URI.new(value) do
      {:ok, value, host}
    else
      _ -> :error
    end
  end

  def public_url(_), do: :error

  # Limitar por bytes é conservador para o Discord e evita cortar um caractere UTF-8 ao meio.
  defp limit(text, max_bytes) when byte_size(text) <= max_bytes, do: text

  defp limit(text, max_bytes) do
    prefix = binary_part(text, 0, max_bytes - byte_size("…"))

    case :unicode.characters_to_binary(prefix) do
      valid when is_binary(valid) -> valid <> "…"
      {:incomplete, valid, _} -> valid <> "…"
    end
  end
end
