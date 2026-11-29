defmodule BUPE.CLITest do
  use ExUnit.Case, async: true

  alias BUPE.CLI

  import ExUnit.CaptureIO

  defp builder(_config, name, _opts) do
    {:ok, name}
  end

  # Runs a command line that must be rejected: returns what it wrote to
  # stderr, after checking the exit status and that stdout stayed empty.
  defp usage_failure(args) do
    stdout =
      capture_io(fn ->
        stderr =
          capture_io(:stderr, fn ->
            assert catch_exit(CLI.main(args, &builder/3)) == {:shutdown, 1}
          end)

        send(self(), {:stderr, stderr})
      end)

    assert stdout == ""
    assert_received {:stderr, stderr}
    stderr
  end

  test "minimum command-line options" do
    fun = fn ->
      CLI.main(["sample", "--page", "egg.xhtml"], &builder/3)
    end

    assert "EPUB successfully generated:\nsample.epub\n" == capture_io(fun)
  end

  test "at least one page is required" do
    output = usage_failure(["sample"])

    assert output =~ "At least one page is required"
    assert output =~ "Usage:\n"
  end

  test "too few arguments" do
    assert usage_failure(["--page", "egg.xhtml"]) =~ "Too few arguments"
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

  test "passes the EPUB version and the cover switch on to the configuration" do
    builder = fn config, name, _opts ->
      send(self(), {:config, config})
      {:ok, name}
    end

    capture_io(fn -> CLI.main(~w(sample -p egg.html --epub-version 2.0 --no-cover), builder) end)
    assert_received {:config, %BUPE.Config{version: "2.0", cover: false}}

    capture_io(fn -> CLI.main(~w(sample -p egg.xhtml), builder) end)
    assert_received {:config, %BUPE.Config{version: "3.0", cover: true}}
  end

  test "lists the EPUB version and the cover switch in the usage" do
    usage = capture_io(fn -> CLI.main(["--help"]) end)

    assert usage =~ "--epub-version"
    assert usage =~ "--no-cover"
  end

  test "rejects more than one title" do
    output = usage_failure(~w(first second --page egg.xhtml))

    assert output =~ "Too many arguments"
    assert output =~ "Usage:\n"
  end

  test "rejects unknown options" do
    output = usage_failure(~w(sample --page egg.xhtml --pge ham.xhtml))

    assert output =~ "--pge"
    assert output =~ "Usage:\n"
  end

  test "rejects options that are missing their value" do
    output = usage_failure(~w(sample --page egg.xhtml --language))

    assert output =~ "--language"
  end

  test "reports a builder failure and exits with an error" do
    failing_builder = fn _config, _name, _opts -> {:error, :enoent} end

    output =
      capture_io(:stderr, fn ->
        assert catch_exit(CLI.main(~w(sample --page egg.xhtml), failing_builder)) ==
                 {:shutdown, 1}
      end)

    assert output =~ "could not write sample.epub: no such file or directory"
  end

  test "reports a failure that is not a file system reason as it is" do
    failing_builder = fn _config, _name, _opts -> {:error, {:unexpected, 42}} end

    output =
      capture_io(:stderr, fn ->
        assert catch_exit(CLI.main(~w(sample --page egg.xhtml), failing_builder)) ==
                 {:shutdown, 1}
      end)

    assert output =~ "{:unexpected, 42}"
  end

  describe "input the builder rejects" do
    defp failing_run(args) do
      capture_io(:stderr, fn ->
        assert catch_exit(CLI.main(args)) == {:shutdown, 1}
      end)
    end

    defp write_page(dir, name) do
      path = Path.join(dir, name)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, "<html xmlns=\"http://www.w3.org/1999/xhtml\"/>")
      path
    end

    @tag :tmp_dir
    test "reports a page that does not exist", %{tmp_dir: tmp_dir} do
      output = Path.join(tmp_dir, "out.epub")
      page = Path.join(tmp_dir, "missing.xhtml")

      stderr = failing_run(["sample", "--page", page, "--output", output])

      assert stderr =~ "Could not generate the EPUB"
      assert stderr =~ "missing.xhtml"
      refute File.exists?(output)
    end

    @tag :tmp_dir
    test "reports pages sharing a base name", %{tmp_dir: tmp_dir} do
      first = write_page(tmp_dir, "part1/index.xhtml")
      second = write_page(tmp_dir, "part2/index.xhtml")
      output = Path.join(tmp_dir, "out.epub")

      stderr = failing_run(["sample", "-p", first, "-p", second, "-o", output])

      assert stderr =~ "Could not generate the EPUB"
      assert stderr =~ "index.xhtml"
    end

    @tag :tmp_dir
    test "reports an output path that cannot be written", %{tmp_dir: tmp_dir} do
      page = write_page(tmp_dir, "page.xhtml")
      output = Path.join(page, "out.epub")

      stderr = failing_run(["sample", "-p", page, "-o", output])

      assert stderr =~ "Could not generate the EPUB: could not write #{output}: "
      refute stderr =~ "EXIT"
    end

    @tag :tmp_dir
    test "reports an invalid language", %{tmp_dir: tmp_dir} do
      page = write_page(tmp_dir, "page.xhtml")
      output = Path.join(tmp_dir, "out.epub")

      stderr = failing_run(["sample", "-p", page, "-o", output, "--language", "12345"])

      assert stderr =~ "Could not generate the EPUB"
      assert stderr =~ "12345"
    end
  end

  test "keeps the stack trace of an unexpected builder crash" do
    crashing_builder = fn _config, _name, _opts -> raise KeyError, key: :oops end

    assert_raise KeyError, fn ->
      capture_io(:stderr, fn -> CLI.main(~w(sample --page egg.xhtml), crashing_builder) end)
    end
  end
end
