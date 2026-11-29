defmodule BUPE.CLITest do
  use ExUnit.Case, async: true

  alias BUPE.CLI

  import ExUnit.CaptureIO

  defp builder(_config, name, _opts) do
    {:ok, name}
  end

  test "minimum command-line options" do
    fun = fn ->
      CLI.main(["sample", "--page", "egg.xhtml"], &builder/3)
    end

    assert "EPUB successfully generated:\nsample.epub\n" == capture_io(fun)
  end

  test "at least one page is required" do
    fun = fn ->
      CLI.main(["sample"])
    end

    assert catch_exit(capture_io(fun)) == {:shutdown, 1}
  end

  test "too few arguments" do
    fun = fn ->
      CLI.main(["--page", "egg.xhtml"])
    end

    assert catch_exit(capture_io(fun)) == {:shutdown, 1}
  end

  test "version" do
    assert capture_io(fn ->
             CLI.main(["--version"])
           end) == "BUPE v#{BUPE.version()}\n"

    assert capture_io(fn ->
             CLI.main(["-v"])
           end) == "BUPE v#{BUPE.version()}\n"
  end

  test "help" do
    assert capture_io(fn ->
             CLI.main(["--help"])
           end) =~ "Usage:\n"

    assert capture_io(fn ->
             CLI.main(["-h"])
           end) =~ "Usage:\n"
  end

  test "passes metadata options on to the configuration" do
    builder = fn config, name, _opts ->
      send(self(), {:config, config})
      {:ok, name}
    end

    capture_io(fn ->
      CLI.main(
        ~w(sample -p egg.xhtml --creator Jane --publisher ACME --unique-identifier uid),
        builder
      )
    end)

    assert_received {:config, config}
    assert %BUPE.Config{title: "sample", pages: ["egg.xhtml"]} = config
    assert %{creator: "Jane", publisher: "ACME", unique_identifier: "uid"} = config
  end

  test "rejects more than one title" do
    output =
      capture_io(fn ->
        assert catch_exit(CLI.main(~w(first second --page egg.xhtml), &builder/3)) ==
                 {:shutdown, 1}
      end)

    assert output =~ "Too many arguments"
    assert output =~ "Usage:\n"
  end

  test "rejects unknown options" do
    output =
      capture_io(fn ->
        assert catch_exit(CLI.main(~w(sample --page egg.xhtml --pge ham.xhtml), &builder/3)) ==
                 {:shutdown, 1}
      end)

    assert output =~ "--pge"
    assert output =~ "Usage:\n"
  end

  test "rejects options that are missing their value" do
    output =
      capture_io(fn ->
        assert catch_exit(CLI.main(~w(sample --page egg.xhtml --language), &builder/3)) ==
                 {:shutdown, 1}
      end)

    assert output =~ "--language"
  end

  test "reports a builder failure and exits with an error" do
    failing_builder = fn _config, _name, _opts -> {:error, :enoent} end

    output =
      capture_io(:stderr, fn ->
        assert catch_exit(CLI.main(~w(sample --page egg.xhtml), failing_builder)) ==
                 {:shutdown, 1}
      end)

    assert output =~ "enoent"
  end
end
