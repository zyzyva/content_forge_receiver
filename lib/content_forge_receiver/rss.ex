defmodule ContentForgeReceiver.RSS do
  @moduledoc """
  Generates RSS 2.0 feed XML from a list of posts.

  ## Usage

      posts = [
        %{
          title: "How We Cut HVAC Costs by 23%",
          url: "https://example.com/posts/hvac-costs",
          description: "We tested 5 units over 30 days.",
          content: "Full markdown or HTML content here.",
          published_at: ~U[2026-03-28 10:00:00Z]
        }
      ]

      xml = ContentForgeReceiver.RSS.generate(posts,
        title: "My Blog",
        description: "Tips and updates",
        link: "https://example.com",
        feed_url: "https://example.com/feed.xml"
      )

      # Write to a file or serve directly:
      File.write!("priv/static/feed.xml", xml)

  ## Post map keys

    - `:title` — post title (required)
    - `:url` — full URL to the post (required)
    - `:description` — short summary shown in feed readers (required)
    - `:content` — full content wrapped in CDATA (optional)
    - `:published_at` — `DateTime` (required)

  ## Options

    - `:title` — feed title (required)
    - `:description` — feed description (required)
    - `:link` — URL of the site (required)
    - `:feed_url` — URL of the feed itself, used for atom:link (required)
    - `:language` — BCP 47 language tag, defaults to `"en"`
    - `:ttl` — minutes clients should cache the feed, defaults to `60`
  """

  @doc """
  Generates an RSS 2.0 feed XML string.

  Posts are sorted most-recent-first before rendering.
  """
  @spec generate(list(map()), keyword()) :: String.t()
  def generate(posts, opts) do
    title = Keyword.fetch!(opts, :title)
    description = Keyword.fetch!(opts, :description)
    link = Keyword.fetch!(opts, :link)
    feed_url = Keyword.fetch!(opts, :feed_url)
    language = Keyword.get(opts, :language, "en")
    ttl = Keyword.get(opts, :ttl, 60)

    sorted_posts = Enum.sort_by(posts, & &1.published_at, {:desc, DateTime})

    items = Enum.map_join(sorted_posts, "\n", &render_item/1)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom" xmlns:content="http://purl.org/rss/1.0/modules/content/">
      <channel>
        <title>#{escape(title)}</title>
        <description>#{escape(description)}</description>
        <link>#{link}</link>
        <atom:link href="#{feed_url}" rel="self" type="application/rss+xml"/>
        <language>#{language}</language>
        <ttl>#{ttl}</ttl>
        <lastBuildDate>#{rfc822(DateTime.utc_now())}</lastBuildDate>
        #{items}
      </channel>
    </rss>
    """
    |> String.trim()
  end

  defp render_item(post) do
    content_block =
      case Map.get(post, :content) do
        nil -> ""
        "" -> ""
        content -> "\n        <content:encoded><![CDATA[#{content}]]></content:encoded>"
      end

    """
        <item>
          <title>#{escape(post.title)}</title>
          <link>#{post.url}</link>
          <guid isPermaLink="true">#{post.url}</guid>
          <description><![CDATA[#{post.description}]]></description>#{content_block}
          <pubDate>#{rfc822(post.published_at)}</pubDate>
        </item>
    """
    |> String.trim_trailing()
  end

  defp escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end

  defp rfc822(%DateTime{} = dt) do
    day = String.pad_leading(to_string(dt.day), 2, "0")
    month = month_abbr(dt.month)
    year = dt.year
    hour = String.pad_leading(to_string(dt.hour), 2, "0")
    min = String.pad_leading(to_string(dt.minute), 2, "0")
    sec = String.pad_leading(to_string(dt.second), 2, "0")
    dow = day_abbr(Date.day_of_week(DateTime.to_date(dt)))

    "#{dow}, #{day} #{month} #{year} #{hour}:#{min}:#{sec} +0000"
  end

  defp month_abbr(1), do: "Jan"
  defp month_abbr(2), do: "Feb"
  defp month_abbr(3), do: "Mar"
  defp month_abbr(4), do: "Apr"
  defp month_abbr(5), do: "May"
  defp month_abbr(6), do: "Jun"
  defp month_abbr(7), do: "Jul"
  defp month_abbr(8), do: "Aug"
  defp month_abbr(9), do: "Sep"
  defp month_abbr(10), do: "Oct"
  defp month_abbr(11), do: "Nov"
  defp month_abbr(12), do: "Dec"

  defp day_abbr(1), do: "Mon"
  defp day_abbr(2), do: "Tue"
  defp day_abbr(3), do: "Wed"
  defp day_abbr(4), do: "Thu"
  defp day_abbr(5), do: "Fri"
  defp day_abbr(6), do: "Sat"
  defp day_abbr(7), do: "Sun"
end
