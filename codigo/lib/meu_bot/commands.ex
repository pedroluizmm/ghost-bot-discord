defmodule MeuBot.Commands do
  @moduledoc "Consulta as fontes públicas, interpreta os dados e prepara as respostas."

  alias MeuBot.{Embeds, Http, Store}

  @hn "https://hn.algolia.com/api/v1/search_by_date"
  @hashlookup "https://hashlookup.circl.lu/lookup/"
  @dns "https://dns.google/resolve"
  @npm "https://registry.npmjs.org/"
  @osv "https://api.osv.dev/v1/query"

  @hash_algorithms %{32 => {"md5", "MD5"}, 40 => {"sha1", "SHA-1"}, 64 => {"sha256", "SHA-256"}}
  @dns_types %{"A" => 1, "AAAA" => 28, "MX" => 15, "TXT" => 16, "NS" => 2, "CNAME" => 5}
  @dns_label ~r/\A[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?\z/i
  @package ~r/\A(?:@[a-z0-9][-a-z0-9._]*\/)?[a-z0-9][-a-z0-9._]*\z/i

  def briefing(http \\ Http) do
    params = [query: "cybersecurity", tags: "story", hitsPerPage: 6]

    with {:ok, data} <- http.get(@hn, params),
         %{"hits" => hits} when is_list(hits) <- data do
      hits
      |> Enum.flat_map(&story_line/1)
      |> Enum.take(3)
      |> case do
        [] -> {:warning, "Briefing", "Nenhuma discussão recente encontrada."}
        stories -> {:ok, "Briefing de cibersegurança", Enum.join(stories, "\n\n")}
      end
    else
      {:error, reason} -> failure("Hacker News Search", reason)
      _ -> failure("Hacker News Search", :unexpected_data)
    end
  end

  def hash(digest, http \\ Http) do
    with {:ok, {endpoint, field}} <- Map.fetch(@hash_algorithms, byte_size(digest)),
         true <- Regex.match?(~r/\A[0-9a-f]+\z/i, digest) do
      digest = String.downcase(digest)
      url = @hashlookup <> endpoint <> "/" <> digest

      case http.get(url, []) do
        {:ok, %{^field => returned} = data} when is_binary(returned) ->
          if String.downcase(returned) == digest do
            {:ok, "Hash encontrado na CIRCL", hash_summary(data, field)}
          else
            failure("CIRCL Hashlookup", :unexpected_data)
          end

        {:error, {:http_status, 404}} ->
          {:warning, "Hash desconhecido",
           "A CIRCL não encontrou esse hash. A ausência de registro não indica que o arquivo seja seguro."}

        {:error, reason} ->
          failure("CIRCL Hashlookup", reason)

        _ ->
          failure("CIRCL Hashlookup", :unexpected_data)
      end
    else
      _ ->
        {:warning, "Hash inválido", "Use MD5, SHA-1 ou SHA-256 em hexadecimal, sem prefixos."}
    end
  end

  def dns(domain, requested_type, http \\ Http) do
    type = String.upcase(requested_type)

    with true <- valid_domain?(domain),
         {:ok, type_id} <- Map.fetch(@dns_types, type) do
      case http.get(@dns, name: domain, type: type) do
        {:ok, %{"Status" => 0} = data} -> dns_records(data, domain, type, type_id)
        {:ok, %{"Status" => 3}} -> {:warning, "NXDOMAIN", "O nome informado não existe no DNS."}
        {:ok, %{"Status" => 2}} -> {:warning, "SERVFAIL", servfail_text()}
        {:ok, %{"Status" => status}} when is_integer(status) -> dns_rcode(status)
        {:ok, _} -> failure("Google Public DNS", :unexpected_data)
        {:error, reason} -> failure("Google Public DNS", reason)
      end
    else
      _ ->
        {:warning, "Argumentos inválidos",
         "Use !dns exemplo.org TIPO. Tipos disponíveis: A, AAAA, MX, TXT, NS e CNAME."}
    end
  end

  def audit(package, http \\ Http) do
    with true <- valid_package?(package),
         encoded = URI.encode(package, &(&1 == ?@ or URI.char_unreserved?(&1))),
         {:ok, data} <- http.get(@npm <> encoded <> "/latest", []),
         {:ok, name, version, deprecated} <- latest_release(data, package) do
      query = %{"package" => %{"ecosystem" => "npm", "name" => name}, "version" => version}
      {level, release} = release_summary(name, version, deprecated)

      case http.post(@osv, query) do
        {:ok, advisories} -> advisory_summary(advisories, level, release)
        {:error, reason} -> failure("OSV", reason, release)
      end
    else
      false ->
        {:warning, "Pacote inválido", "Use !audit pacote ou !audit @escopo/pacote."}

      {:error, {:http_status, 404}} ->
        {:warning, "Pacote não encontrado", "O npm não retornou o pacote informado."}

      {:error, reason} ->
        failure("npm Registry", reason)
    end
  end

  def casebook(["add", text], user_id) do
    case Store.add(user_id, text) do
      :ok ->
        {:ok, "Registro salvo", "O registro foi gravado no seu caderno local."}

      {:error, {:invalid_text, max}} ->
        {:warning, "Texto inválido",
         "Envie um texto de 1 a #{max} bytes. Letras acentuadas e emojis ocupam mais de um byte."}

      {:error, {:full, max}} ->
        {:warning, "Caderno cheio", "Este protótipo aceita até #{max} registros por usuário."}

      {:error, :unavailable} ->
        unavailable_store()

      {:error, :write_failed} ->
        {:error, "Falha de gravação",
         "O registro não foi confirmado. Os dados em memória foram preservados."}
    end
  end

  def casebook(["list"], user_id) do
    case Store.list(user_id) do
      {:ok, []} ->
        {:ok, "Seus registros", "O caderno está vazio."}

      {:ok, records} ->
        lines =
          records
          |> Enum.with_index(1)
          |> Enum.map_join("\n", fn {record, index} ->
            "#{index}. #{Embeds.plain(record)}"
          end)

        {:ok, "Seus registros", lines}

      {:error, :unavailable} ->
        unavailable_store()
    end
  end

  def casebook(_, _),
    do: {:warning, "Uso do caderno", "Use !case add TEXTO ou !case list em uma mensagem direta."}

  defp story_line(%{"title" => title, "objectID" => id} = hit)
       when is_binary(title) and is_binary(id) and title != "" do
    discussion = "https://news.ycombinator.com/item?id=" <> URI.encode_www_form(id)

    case Embeds.public_url(hit["url"]) do
      {:ok, url, source} ->
        ["**#{Embeds.plain(title, 200)}**\nFonte · #{Embeds.plain(source, 100)}\n<#{url}>"]

      :error ->
        ["**#{Embeds.plain(title, 200)}**\nFonte · Hacker News\n<#{discussion}>"]
    end
  end

  defp story_line(_), do: []

  defp hash_summary(data, algorithm) do
    [
      "**Algoritmo** · #{algorithm}",
      hash_field("Nome catalogado", data["FileName"]),
      hash_field("Tamanho informado em bytes", data["FileSize"]),
      hash_field("Fonte", data["source"]),
      "A presença em uma base pública não comprova que o arquivo seja seguro."
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  defp hash_field(label, value) when is_integer(value),
    do: hash_field(label, Integer.to_string(value))

  defp hash_field(label, value) when is_binary(value) and value != "",
    do: "**#{label}** · #{Embeds.plain(value)}"

  defp hash_field(_, _), do: nil

  defp valid_domain?(domain) do
    name = String.replace_suffix(domain, ".", "")
    labels = String.split(name, ".")

    byte_size(name) <= 253 and length(labels) >= 2 and
      Enum.all?(labels, &Regex.match?(@dns_label, &1)) and
      Regex.match?(~r/[a-z]/i, List.last(labels))
  end

  defp dns_records(data, domain, type, type_id) do
    case Map.get(data, "Answer", []) do
      answers when is_list(answers) ->
        records =
          Enum.flat_map(answers, fn
            %{"type" => ^type_id, "data" => value} when is_binary(value) -> [value]
            _ -> []
          end)

        format_dns(records, domain, type)

      _ ->
        failure("Google Public DNS", :unexpected_data)
    end
  end

  # O resolvedor respondeu: o erro é do nome consultado, não indisponibilidade da fonte.
  defp servfail_text,
    do:
      "O resolvedor não obteve uma resposta válida para esse nome. " <>
        "Pode indicar falha de DNSSEC ou do servidor autoritativo."

  defp dns_rcode(status),
    do: {:warning, "Erro de DNS", "O resolvedor respondeu com o código DNS #{status}."}

  defp format_dns([], _, type) do
    {:warning, "Sem registros", "A resposta DNS foi NOERROR, sem registros #{type}."}
  end

  defp format_dns(records, domain, "MX") do
    if Enum.any?(records, &(String.split(&1) == ["0", "."])) do
      {:warning, "Null MX", "#{Embeds.plain(domain)} declara que não recebe e-mail."}
    else
      dns_lines(records, domain, "MX")
    end
  end

  defp format_dns(records, domain, type), do: dns_lines(records, domain, type)

  defp dns_lines(records, domain, type) do
    lines =
      records
      |> Enum.take(8)
      |> Enum.map_join("\n", &("- " <> Embeds.plain(&1)))

    {:ok, "DNS | #{type}",
     "**#{Embeds.plain(domain)}**\n#{lines}\n#{length(records)} registro(s) retornado(s)."}
  end

  defp valid_package?(name), do: byte_size(name) <= 214 and Regex.match?(@package, name)

  defp latest_release(
         %{"name" => name, "version" => version} = data,
         requested
       )
       when is_binary(name) and is_binary(version) do
    with true <- valid_package?(name) and String.downcase(name) == String.downcase(requested),
         {:ok, _} <- Version.parse(version) do
      {:ok, name, version, data["deprecated"]}
    else
      _ -> {:error, :unexpected_data}
    end
  end

  defp latest_release(_, _), do: {:error, :unexpected_data}

  defp release_summary(name, version, deprecated) do
    release = "**#{Embeds.plain(name)}** · latest #{Embeds.plain(version)}"

    if is_binary(deprecated) and String.trim(deprecated) != "" do
      {:warning, release <> "\n**Versão depreciada** · #{Embeds.plain(deprecated, 300)}"}
    else
      {:ok, release}
    end
  end

  defp advisory_summary(data, level, release) do
    has_more = is_binary(data["next_page_token"]) and data["next_page_token"] != ""

    case Map.get(data, "vulns", []) do
      [] when has_more ->
        {:warning, "Auditoria npm",
         release <> "\nA OSV sinalizou páginas adicionais. O resultado é inconclusivo."}

      [] ->
        {level, "Auditoria npm",
         release <>
           "\nA OSV não retornou vulnerabilidades conhecidas para essa versão. Isso não garante segurança."}

      items when is_list(items) ->
        lines = items |> Enum.flat_map(&advisory_line/1) |> Enum.take(5)

        case lines do
          [] ->
            failure("OSV", :unexpected_data, release)

          _ ->
            suffix = if has_more, do: " A OSV sinalizou páginas adicionais.", else: ""
            detail = "#{length(items)} aviso(s) na primeira página.#{suffix}"
            {:warning, "Auditoria npm", Enum.join([release, detail | lines], "\n")}
        end

      _ ->
        failure("OSV", :unexpected_data, release)
    end
  end

  defp advisory_line(%{"id" => id} = item) when is_binary(id) do
    if Regex.match?(~r/\A[a-z0-9][a-z0-9._-]{0,79}\z/i, id) do
      link = "https://osv.dev/vulnerability/" <> id
      summary = item["summary"]

      detail =
        if is_binary(summary) and summary != "", do: " · " <> Embeds.plain(summary, 220), else: ""

      ["- <#{link}>#{detail}"]
    else
      []
    end
  end

  defp advisory_line(_), do: []

  defp unavailable_store(),
    do:
      {:error, "Caderno indisponível",
       "O arquivo local precisa ser revisado antes de reiniciar o bot."}

  defp failure(provider, reason, context \\ nil) do
    text =
      case reason do
        {:http_status, 429} ->
          "Limite temporário de requisições atingido. Aguarde e tente depois."

        {:http_status, status} ->
          "A consulta retornou HTTP #{status}."

        :timeout ->
          "O cliente HTTP informou tempo limite. Se persistir, verifique a conexão e a validade dos certificados."

        :network ->
          "Não foi possível conectar à fonte."

        _ ->
          "A fonte retornou dados em formato inesperado."
      end

    body = if context, do: context <> "\n" <> text, else: text
    {:error, "#{provider} indisponível", body}
  end
end
