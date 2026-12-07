defmodule MeuBot.Http do
  @moduledoc "Executa as requisições JSON às APIs externas."

  @options [timeout: 4_000, recv_timeout: 6_000, follow_redirect: false]

  def get(url, params \\ []) do
    url
    |> HTTPoison.get([], Keyword.put(@options, :params, params))
    |> decode()
  end

  def post(url, payload) do
    with {:ok, body} <- Jason.encode(payload) do
      url
      |> HTTPoison.post(body, [{"content-type", "application/json"}], @options)
      |> decode()
    end
  end

  defp decode({:ok, %HTTPoison.Response{status_code: status, body: body}})
       when status in 200..299 do
    case Jason.decode(body) do
      {:ok, data} when is_map(data) -> {:ok, data}
      _ -> {:error, :invalid_json}
    end
  end

  defp decode({:ok, %HTTPoison.Response{status_code: status}}),
    do: {:error, {:http_status, status}}

  defp decode({:error, %HTTPoison.Error{reason: reason}})
       when reason in [:timeout, :connect_timeout, :recv_timeout],
       do: {:error, :timeout}

  defp decode({:error, %HTTPoison.Error{}}), do: {:error, :network}
end
