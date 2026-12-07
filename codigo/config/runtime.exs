import Config

config :meu_bot,
  start_discord: config_env() != :test,
  store_path: Path.expand("../data/cases.json", __DIR__)

if config_env() != :test do
  token = System.get_env("DISCORD_BOT_TOKEN", "") |> String.trim()

  if token == "" do
    raise "Defina DISCORD_BOT_TOKEN no ambiente antes de iniciar o GHOST."
  end

  # O Nostrum 0.10.4 pode mascarar a falha ao decodificar o ID com um KeyError.
  valid_token_shape =
    with [_, encoded_id] <- Regex.run(~r/\A([\w-]+)\.[\w-]+\.[\w-]+\z/, token),
         {:ok, decoded_id} <- Base.decode64(encoded_id, padding: false),
         {id, ""} when id > 0 <- Integer.parse(decoded_id) do
      true
    else
      _ -> false
    end

  unless valid_token_shape do
    raise "DISCORD_BOT_TOKEN não tem o formato de um token de bot: " <>
            "esperava três partes separadas por ponto e um ID de bot codificado na primeira."
  end

  :ok =
    :logger.add_primary_filter(:ghost_discord_token, {&MeuBot.Application.filter_log/2, token})

  config :nostrum,
    token: token,
    gateway_intents: [:guilds, :guild_messages, :direct_messages, :message_content],
    ffmpeg: false,
    youtubedl: false,
    streamlink: false
end
