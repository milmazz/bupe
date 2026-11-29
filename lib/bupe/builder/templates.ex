defmodule BUPE.Builder.Templates do
  @moduledoc false

  require EEx

  defp get_content_path(%{href: href}) do
    path = Path.basename(href)
    "content/#{path}"
  end

  # Metadata is plain text supplied by the caller, so it must be escaped before
  # it lands in an XML document; a bare `&` or `<` makes the file unparseable.
  defp escape(value), do: value |> to_string() |> escape("")

  defp escape(<<?&, rest::binary>>, acc), do: escape(rest, <<acc::binary, "&amp;">>)
  defp escape(<<?<, rest::binary>>, acc), do: escape(rest, <<acc::binary, "&lt;">>)
  defp escape(<<?>, rest::binary>>, acc), do: escape(rest, <<acc::binary, "&gt;">>)
  defp escape(<<?", rest::binary>>, acc), do: escape(rest, <<acc::binary, "&quot;">>)
  defp escape(<<?', rest::binary>>, acc), do: escape(rest, <<acc::binary, "&#39;">>)
  defp escape(<<char, rest::binary>>, acc), do: escape(rest, <<acc::binary, char>>)
  defp escape(<<>>, acc), do: acc

  templates = [
    content_template: [:config],
    ncx_template: [:config],
    nav_template: [:config],
    title_template: [:config]
  ]

  Enum.each(templates, fn {name, args} ->
    filename = Path.expand("templates/#{name}.eex", __DIR__)
    @doc false
    EEx.function_from_file(:def, name, filename, args)
  end)
end
