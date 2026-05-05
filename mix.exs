defmodule ContentForgeReceiver.MixProject do
  use Mix.Project

  def project do
    [
      app: :content_forge_receiver,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: "Webhook receiver plug for ContentForge blog publishing",
      package: package()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto]
    ]
  end

  defp deps do
    [
      {:plug, "~> 1.19"},
      {:req, "~> 0.5.17"},
      {:jason, "~> 1.4"},
      {:earmark, "~> 1.4"},
      {:plug_cowboy, "~> 2.7", only: :test},

      {:ex_doc, ">= 0.0.0", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => "https://github.com/zyzyva/content_forge_receiver"}
    ]
  end
end
