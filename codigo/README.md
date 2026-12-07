# GHOST — Cyber Intelligence System

## Versões e dependências

O projeto foi validado com Elixir **1.18.4** e Erlang/OTP **27.3.4.20**. O [mix.lock](mix.lock) fixa Nostrum 0.10.4, HTTPoison 3.0.1, Jason 1.4.5 e as dependências transitivas.

## Instalação no Windows

### Preparação portátil em uma nova instalação

A pasta proposta para os binários e os caches é `%LOCALAPPDATA%\GHOST\toolchain`. Ela sobrevive ao fechamento do VS Code e a reinicializações, e fica fora do diretório que o Windows usa para arquivos temporários. O preparo abaixo é feito uma vez, com os ZIPs oficiais e a verificação SHA-256. Se a cópia já estiver preparada nesse caminho, vá para a ativação da sessão.

```powershell
$ghostToolchain = Join-Path $env:LOCALAPPDATA 'GHOST\toolchain'
$ghostDownloads = Join-Path $env:TEMP ('ghost-install-' + [guid]::NewGuid().ToString('N'))
$ghostArchives = @(
    @{
        Directory = 'elixir'
        Url = 'https://github.com/elixir-lang/elixir/releases/download/v1.18.4/elixir-otp-27.zip'
        Sha256 = '5be18f35e329f7c5914a80dd9f323d7bbb144616df1ed16f6f0862a1900b4bb5'
    }
    @{
        Directory = 'otp'
        Url = 'https://github.com/erlang/otp/releases/download/OTP-27.3.4.20/otp_win64_27.3.4.20.zip'
        Sha256 = '029505327f29565c40395a3719f5ca0e3b5b8fe72b2f2fabdfb12766068f63d0'
    }
)
foreach ($archive in $ghostArchives) {
    $destination = Join-Path $ghostToolchain $archive.Directory
    if (Test-Path -LiteralPath $destination) { throw "Já existe uma instalação em $destination." }
}
New-Item -ItemType Directory -Path $ghostDownloads, $ghostToolchain -Force | Out-Null
foreach ($archive in $ghostArchives) {
    $zip = Join-Path $ghostDownloads ($archive.Directory + '.zip')
    curl.exe --fail --silent --show-error --location $archive.Url --output $zip
    if ($LASTEXITCODE -ne 0) { throw "Falha ao baixar $($archive.Directory)." }
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $archive.Sha256) {
        throw "SHA-256 divergente para $($archive.Directory)."
    }
    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $ghostToolchain $archive.Directory) -ErrorAction Stop
    Remove-Item -LiteralPath $zip
}
Remove-Item -LiteralPath $ghostDownloads
```

### Ativação em cada nova sessão PowerShell

As variáveis abaixo valem só para o processo atual. Execute o bloco com o PowerShell aberto na pasta do projeto (a pasta que contém `mix.exs`).

```powershell
$ghostToolchain = Join-Path $env:LOCALAPPDATA 'GHOST\toolchain'
if (-not (Test-Path -LiteralPath (Join-Path $ghostToolchain 'elixir\bin\mix.bat'))) {
    throw "Toolchain GHOST ausente em $ghostToolchain."
}
$env:Path = "$ghostToolchain\elixir\bin;$ghostToolchain\otp\bin;$env:Path"
$env:MIX_HOME = Join-Path $ghostToolchain 'mix'
$env:HEX_HOME = Join-Path $ghostToolchain 'hex'
if (-not (Test-Path -LiteralPath '.\mix.exs')) { throw 'Abra o PowerShell na pasta do projeto (onde está mix.exs).' }
elixir.bat --version
```

Em um novo ambiente de dependências, prepare Hex, Rebar e os pacotes do projeto:

```powershell
mix.bat local.hex --force
mix.bat local.rebar --force
mix.bat deps.get
```

Para conferir a compilação:

```powershell
mix.bat compile --force --warnings-as-errors
```

## Configuração e execução no Discord

1. Crie uma aplicação chamada **GHOST** no Developer Portal. Abra **Bot**, habilite **Message Content Intent** e salve. [Developer Portal](https://discord.com/developers/applications) · [Intents do Gateway](https://docs.discord.com/developers/events/gateway#gateway-intents)
2. Em **Installation**, configure **Guild Install** com o escopo `bot` e as permissões **View Channel**, **Send Messages** e **Embed Links**. Abra o link de instalação, selecione um servidor privado onde possa instalar apps e confirme que a função do bot tem as mesmas permissões no canal de teste. [Instalação no Discord](https://docs.discord.com/developers/quick-start/getting-started) · [Permissões](https://docs.discord.com/developers/topics/permissions)
3. Ative o ambiente em uma sessão local do PowerShell. Obtenha o token na aba **Bot** e insira-o apenas no prompt abaixo. O valor fica no ambiente da sessão durante a execução. Mantenha-o fora do histórico, do chat, de arquivos e de capturas de tela.

```powershell
$ghostSecureToken = Read-Host 'Token do bot GHOST' -AsSecureString
$env:DISCORD_BOT_TOKEN = [System.Net.NetworkCredential]::new('', $ghostSecureToken).Password
Remove-Variable -Name ghostSecureToken
try {
    mix.bat run --no-halt
} finally {
    Remove-Item Env:DISCORD_BOT_TOKEN -ErrorAction SilentlyContinue
}
```

4. Aguarde **GHOST** aparecer online e envie `!briefing` em um canal ao qual o bot tenha acesso. Para usar `!case`, abra uma mensagem direta com o bot.

## Comandos e APIs

| Comando | Resultado | Fonte |
|---|---|---|
| `!briefing` | Até três discussões ou notícias recentes sobre cibersegurança, com título, fonte e link. | [Hacker News Search API](https://hn.algolia.com/api) |
| `!hash e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` | Metadados públicos associados ao digest. Aceita MD5, SHA-1 ou SHA-256 em hexadecimal. Use apenas hashes que possam ser enviados a um serviço público. | [CIRCL Hashlookup](https://hashlookup.circl.lu/) |
| `!dns example.com MX` | Consulta registros públicos `A`, `AAAA`, `MX`, `TXT`, `NS` ou `CNAME` para um nome DNS por vez. | [Google Public DNS JSON API](https://developers.google.com/speed/public-dns/docs/doh/json) |
| `!audit is-number` | Usa nome e versão `latest` do npm para consultar avisos da OSV. Informa eventual depreciação da versão. | [npm Registry](https://api-docs.npmjs.com/) · [OSV Query](https://github.com/google/osv.dev/blob/master/docs/api/post-v1-query.md) |
| `!case add Revisar registros MX` e `!case list` | Em DM, grava e lista registros locais associados ao seu ID do Discord. | JSON local |

## Módulos

| Módulo | Responsabilidade |
|---|---|
| [`MeuBot.Application`](lib/meu_bot/application.ex) | Inicia a árvore de supervisão do bot. |
| [`MeuBot.Consumer`](lib/meu_bot/consumer.ex) | Recebe eventos de mensagem do Discord e encaminha os comandos. |
| [`MeuBot.Commands`](lib/meu_bot/commands.ex) | Valida os argumentos e executa a lógica dos cinco comandos. |
| [`MeuBot.Http`](lib/meu_bot/http.ex) | Centraliza as requisições HTTP e a leitura das respostas JSON. |
| [`MeuBot.Embeds`](lib/meu_bot/embeds.ex) | Formata as respostas enviadas ao Discord como embeds. |
| [`MeuBot.Store`](lib/meu_bot/store.ex) | Carrega, grava e lista os registros do caderno por usuário. |

## Persistência em JSON

O comando `!case add` grava os registros em `data/cases.json`, agrupados pelo ID do usuário no Discord. O bot carrega o arquivo ao iniciar, e `!case list` recupera os registros do usuário mesmo após uma reinicialização. O caminho do arquivo e a leitura de `DISCORD_BOT_TOKEN` são definidos em [config/runtime.exs](config/runtime.exs). As dependências são declaradas em [mix.exs](mix.exs).
