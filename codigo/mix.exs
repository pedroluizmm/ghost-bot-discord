defmodule MeuBot.MixProject do
  use Mix.Project

  def project do
    [
      app: :meu_bot,
      version: "0.1.0",
      elixir: "~> 1.18.0",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {MeuBot.Application, []}
    ]
  end

  defp deps do
    [
      {:nostrum, "0.10.4", runtime: Mix.env() != :test},
      {:httpoison, "~> 3.0.0"},
      {:jason, "~> 1.4.0"}
    ]
  end
end
