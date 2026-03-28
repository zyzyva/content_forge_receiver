defmodule ContentForgeReceiver.RSSTest do
  use ExUnit.Case, async: true

  alias ContentForgeReceiver.RSS

  @posts [
    %{
      title: "How We Cut HVAC Costs by 23%",
      url: "https://example.com/posts/hvac-costs",
      description: "We tested 5 units over 30 days. Here's the data.",
      content: "# How We Cut HVAC Costs\n\nWe tested 5 units...",
      published_at: ~U[2026-03-28 10:00:00Z]
    },
    %{
      title: "Summer Maintenance Checklist",
      url: "https://example.com/posts/summer-checklist",
      description: "What to do before the heat hits.",
      content: "# Summer Checklist\n\nStart with the filter...",
      published_at: ~U[2026-03-20 09:00:00Z]
    }
  ]

  @feed_opts [
    title: "Tri-Cities HVAC Blog",
    description: "Tips, data, and updates from Tri-Cities HVAC",
    link: "https://example.com",
    feed_url: "https://example.com/feed.xml"
  ]

  describe "generate/2" do
    test "returns a string" do
      result = RSS.generate(@posts, @feed_opts)
      assert is_binary(result)
    end

    test "includes XML declaration" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.starts_with?(result, ~s(<?xml version="1.0" encoding="UTF-8"?>))
    end

    test "includes RSS 2.0 root element" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, ~s(version="2.0"))
    end

    test "includes channel title" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "<title>Tri-Cities HVAC Blog</title>")
    end

    test "includes channel description" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "Tips, data, and updates from Tri-Cities HVAC")
    end

    test "includes channel link" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "<link>https://example.com</link>")
    end

    test "includes atom:link self-reference" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "https://example.com/feed.xml")
    end

    test "includes one item per post" do
      result = RSS.generate(@posts, @feed_opts)
      assert result |> String.split("<item>") |> length() == length(@posts) + 1
    end

    test "includes post titles" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "How We Cut HVAC Costs by 23%")
      assert String.contains?(result, "Summer Maintenance Checklist")
    end

    test "includes post links" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "https://example.com/posts/hvac-costs")
      assert String.contains?(result, "https://example.com/posts/summer-checklist")
    end

    test "includes post descriptions" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "We tested 5 units over 30 days")
    end

    test "includes pubDate in RFC 822 format" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "<pubDate>")
      assert String.contains?(result, "2026")
    end

    test "includes CDATA-wrapped content in description" do
      result = RSS.generate(@posts, @feed_opts)
      assert String.contains?(result, "<![CDATA[")
    end

    test "returns empty channel with no posts" do
      result = RSS.generate([], @feed_opts)
      assert String.contains?(result, "<channel>")
      refute String.contains?(result, "<item>")
    end

    test "escapes special characters in title" do
      posts = [
        %{
          title: "Savings > $1,000 & counting",
          url: "https://example.com/savings",
          description: "Big wins.",
          content: "Content here.",
          published_at: ~U[2026-03-28 10:00:00Z]
        }
      ]

      result = RSS.generate(posts, @feed_opts)
      assert String.contains?(result, "&amp;")
      refute String.contains?(result, " & ")
    end

    test "orders items most recent first" do
      result = RSS.generate(@posts, @feed_opts)
      hvac_pos = :binary.match(result, "hvac-costs") |> elem(0)
      checklist_pos = :binary.match(result, "summer-checklist") |> elem(0)
      assert hvac_pos < checklist_pos
    end
  end
end
