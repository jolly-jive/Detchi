defmodule Detchi.Lock do
  @moduledoc """
  The lock of `<data_dir>`, which keeps a second `detchi run` off the
  same records (docs/basic-design.md, 3): two would append to the same
  files, and the Housekeeper of one would compress and delete files that
  the other is writing.

  OTP has no flock(2), so a child holds the lock: `/bin/sh` opens
  `<data_dir>/.detchi.lock`, takes it with `flock -n`, and becomes `cat`,
  which reads the port until it is closed. The lock is the kernel's: it
  is released however the VM ends, SIGKILL included (the pipe is closed,
  and `cat` reads its end), and it holds against every process that
  opens the same file, in another container on the same volume too.
  """

  @file_name ".detchi.lock"

  # $1: the lock file, $2: the flock command. The file is opened for
  # reading only: one made by another user (0644) can be locked as well.
  #
  # `cat` ignores the signals that stop Detchi, which may reach the whole
  # group (systemd sends SIGTERM to every process of the unit by
  # default): it must not end before Detchi has written its stop lines,
  # nor look like a lost lock. It ends when the VM closes the port.
  @script """
  exec 9<"$1" || exit 70
  command -v "$2" >/dev/null || exit 127
  "$2" -n 9 || exit 75
  trap '' HUP INT TERM
  echo locked
  exec cat >/dev/null
  """

  @timeout_ms 10_000

  @doc "The path of the lock file of `data_dir`."
  @spec path(Path.t()) :: Path.t()
  def path(data_dir), do: Path.join(data_dir, @file_name)

  @doc """
  Takes the lock of `data_dir`, making the directory and the lock file
  if they are missing. The lock is held until the returned port is
  closed, which it is when the calling process exits.

  `flock` is the command that takes the lock (for the tests).
  """
  @spec acquire(Path.t(), String.t()) :: {:ok, port()} | {:error, String.t()}
  def acquire(data_dir, flock \\ "flock") do
    path = path(data_dir)

    with :ok <- make_dir(data_dir),
         :ok <- make_file(path) do
      lock(path, flock)
    end
  end

  defp make_dir(dir) do
    case File.mkdir_p(dir) do
      :ok -> :ok
      {:error, errno} -> {:error, "cannot create #{dir} (#{errno})"}
    end
  end

  # 0644 whatever the umask is, like the record files
  # (docs/basic-design.md, 9.2). An existing file is left as it is.
  defp make_file(path) do
    case :file.open(path, [:write, :exclusive, :raw]) do
      {:ok, fd} ->
        :ok = :file.close(fd)

        case :file.change_mode(path, 0o644) do
          :ok -> :ok
          {:error, errno} -> {:error, "cannot create #{path} (#{errno})"}
        end

      {:error, :eexist} ->
        :ok

      {:error, errno} ->
        {:error, "cannot create #{path} (#{errno})"}
    end
  end

  defp lock(path, flock) do
    port =
      Port.open({:spawn_executable, "/bin/sh"}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:line, 1024},
        args: ["-c", @script, "detchi-lock", path, flock]
      ])

    await(port, path, flock, [])
  rescue
    error in ErlangError -> {:error, "cannot run /bin/sh to lock #{path} (#{error.original})"}
  end

  defp await(port, path, flock, output) do
    receive do
      {^port, {:data, {:eol, "locked"}}} ->
        {:ok, port}

      {^port, {:data, {_, line}}} ->
        await(port, path, flock, [line | output])

      {^port, {:exit_status, status}} ->
        {:error, describe(status, path, flock, output |> Enum.reverse() |> Enum.join("; "))}
    after
      @timeout_ms ->
        Port.close(port)
        {:error, "cannot lock #{path} (no answer from #{flock})"}
    end
  end

  defp describe(75, path, _flock, ""),
    do: "another detchi run is using #{Path.dirname(path)} (#{path} is locked)"

  defp describe(127, path, flock, _output),
    do: "cannot lock #{path} (#{flock} not found; it is in util-linux, or BusyBox)"

  defp describe(_status, path, _flock, ""), do: "cannot lock #{path}"
  defp describe(_status, path, _flock, output), do: "cannot lock #{path} (#{output})"
end
