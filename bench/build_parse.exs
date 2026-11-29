# Benchmarks `BUPE.build/3` and `BUPE.parse/1` on a synthetic book.
#
#     mix run bench/build_parse.exs
#
# The book is made of compressible XHTML pages and incompressible images, the
# mix a real EPUB has. Scale it with the PAGES and IMAGES environment
# variables (defaults: 400 pages of ~30 KB and 60 images of 300 KB).

pages_count = "PAGES" |> System.get_env("400") |> String.to_integer()
images_count = "IMAGES" |> System.get_env("60") |> String.to_integer()

dir = Path.join(System.tmp_dir!(), "bupe-bench-#{System.unique_integer([:positive])}")
File.mkdir_p!(dir)

words =
  ~w(lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua)

paragraph = fn ->
  "<p>" <> Enum.map_join(1..12, " ", fn _ -> Enum.random(words) end) <> "</p>\n"
end

pages =
  for index <- 1..pages_count do
    path = Path.join(dir, "chapter-#{index}.xhtml")

    File.write!(path, """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE html>
    <html xmlns="http://www.w3.org/1999/xhtml">
      <head><title>Chapter #{index}</title></head>
      <body>
        <h1>Chapter #{index}</h1>
        #{Enum.map_join(1..400, fn _ -> paragraph.() end)}
      </body>
    </html>
    """)

    path
  end

# Random bytes stand in for JPEG data: like a real photo, they do not deflate.
images =
  for index <- 1..images_count do
    path = Path.join(dir, "image-#{index}.jpg")
    File.write!(path, :crypto.strong_rand_bytes(300_000))
    path
  end

config = BUPE.Config.new(%{title: "Benchmark", pages: pages, images: images})
output = Path.join(dir, "benchmark.epub")

{:ok, ^output} = BUPE.build(config, output)
epub = File.read!(output)

megabytes = fn bytes -> Float.round(bytes / 1_048_576, 1) end
sources = (pages ++ images) |> Enum.map(&File.stat!(&1).size) |> Enum.sum()

IO.puts(
  "#{pages_count} pages and #{images_count} images, " <>
    "#{megabytes.(sources)} MB of sources, #{megabytes.(byte_size(epub))} MB archive\n"
)

Benchee.run(
  %{
    "build to memory" => fn -> {:ok, _} = BUPE.build(config, output, [:memory]) end,
    "build to file" => fn -> {:ok, _} = BUPE.build(config, output) end,
    "parse binary" => fn -> %BUPE.Config{} = BUPE.parse(epub) end,
    "parse file" => fn -> %BUPE.Config{} = BUPE.parse(output) end,
    "parse file, content: false" => fn ->
      %BUPE.Config{} = BUPE.parse(output, content: false)
    end,
    "parse binary, content: false" => fn ->
      %BUPE.Config{} = BUPE.parse(epub, content: false)
    end
  },
  time: 5,
  memory_time: 1,
  print: [configuration: false]
)

File.rm_rf!(dir)
