defmodule MeuBot.Store do
  @moduledoc "Gerencia os registros por usuário e persiste cada atualização em JSON."

  use GenServer
  require Logger

  @max_entries 10
  @max_text_bytes 180

  def start_link(opts) do
    path = Keyword.get_lazy(opts, :path, fn -> Application.fetch_env!(:meu_bot, :store_path) end)
    GenServer.start_link(__MODULE__, path, name: __MODULE__)
  end

  def add(user_id, text) when is_integer(user_id) and user_id > 0 and is_binary(text) do
    text = String.trim(text)

    if text != "" and byte_size(text) <= @max_text_bytes do
      GenServer.call(__MODULE__, {:add, Integer.to_string(user_id), text})
    else
      {:error, {:invalid_text, @max_text_bytes}}
    end
  end

  def list(user_id) when is_integer(user_id) and user_id > 0 do
    GenServer.call(__MODULE__, {:list, Integer.to_string(user_id)})
  end

  @impl true
  def init(path) do
    case load(path) do
      {:ok, records} ->
        {:ok, {:ready, path, records}}

      {:error, reason} ->
        Logger.warning(
          "GHOST: armazenamento indisponível na inicialização (#{load_error(reason)})."
        )

        {:ok, :unavailable}
    end
  end

  @impl true
  def handle_call(_request, _from, :unavailable),
    do: {:reply, {:error, :unavailable}, :unavailable}

  def handle_call({:list, user_id}, _from, {:ready, _path, records} = state) do
    {:reply, {:ok, Map.get(records, user_id, [])}, state}
  end

  def handle_call({:add, user_id, text}, _from, {:ready, path, records} = state) do
    entries = Map.get(records, user_id, [])

    if length(entries) >= @max_entries do
      {:reply, {:error, {:full, @max_entries}}, state}
    else
      updated = Map.put(records, user_id, entries ++ [text])

      case persist(path, updated) do
        :ok -> {:reply, :ok, {:ready, path, updated}}
        {:error, _} -> {:reply, {:error, :write_failed}, state}
      end
    end
  end

  defp load(path) do
    case File.read(path) do
      {:ok, payload} -> decode_records(payload)
      {:error, :enoent} -> {:ok, %{}}
      {:error, _} -> {:error, :read_failed}
    end
  end

  defp decode_records(payload) do
    with {:ok, records} when is_map(records) <- Jason.decode(payload),
         true <- Enum.all?(records, &valid_user_records?/1) do
      {:ok, records}
    else
      _ -> {:error, :invalid_file}
    end
  end

  defp valid_user_records?({id, entries}) when is_list(entries) do
    Regex.match?(~r/\A[1-9][0-9]*\z/, id) and Enum.all?(entries, &is_binary/1)
  end

  defp valid_user_records?(_), do: false

  defp load_error(:invalid_file), do: "JSON ou estrutura inválida"
  defp load_error(:read_failed), do: "falha de leitura"

  defp persist(path, records) do
    suffix = 8 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    temp = path <> ".tmp-" <> suffix

    with {:ok, payload} <- Jason.encode(records),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(temp, payload, [:exclusive, :binary]),
         :ok <- File.rename(temp, path) do
      :ok
    else
      {:error, :eexist} = error ->
        error

      {:error, _} = error ->
        File.rm(temp)
        error
    end
  end
end
