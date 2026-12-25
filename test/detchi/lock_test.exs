defmodule Detchi.LockTest do
  use ExUnit.Case, async: true

  alias Detchi.Lock

  @moduletag :tmp_dir

  test "makes data_dir and a 0644 lock file, and holds the lock", %{tmp_dir: dir} do
    data_dir = Path.join(dir, "data/records")

    assert {:ok, lock} = Lock.acquire(data_dir)
    assert {:ok, %File.Stat{type: :regular, mode: mode}} = File.stat(Lock.path(data_dir))
    assert Bitwise.band(mode, 0o777) == 0o644

    assert {:error, message} = Lock.acquire(data_dir)

    assert message ==
             "another detchi run is using #{data_dir} (#{data_dir}/.detchi.lock is locked)"

    Port.close(lock)
    assert {:ok, _} = acquire_soon(data_dir)
  end

  test "the lock is released when its owner exits", %{tmp_dir: dir} do
    test = self()

    owner =
      spawn(fn ->
        send(test, {:acquired, Lock.acquire(dir)})
        Process.sleep(:infinity)
      end)

    assert_receive {:acquired, {:ok, _}}, 5_000
    assert {:error, "another detchi run" <> _} = Lock.acquire(dir)

    Process.exit(owner, :kill)
    assert {:ok, _} = acquire_soon(dir)
  end

  # As one made by another user would be.
  test "a lock file that cannot be written is used as it is", %{tmp_dir: dir} do
    path = Lock.path(dir)
    File.write!(path, "")
    File.chmod!(path, 0o444)

    assert {:ok, _} = Lock.acquire(dir)
    assert {:ok, %File.Stat{mode: mode}} = File.stat(path)
    assert Bitwise.band(mode, 0o777) == 0o444
  end

  test "an error when data_dir cannot be made", %{tmp_dir: dir} do
    file = Path.join(dir, "file")
    File.write!(file, "")

    assert {:error, "cannot create #{file}/data (enotdir)"} ==
             Lock.acquire(Path.join(file, "data"))
  end

  test "an error when flock is not found", %{tmp_dir: dir} do
    assert {:error, message} = Lock.acquire(dir, "detchi-no-such-flock")

    assert message ==
             "cannot lock #{dir}/.detchi.lock (detchi-no-such-flock not found; " <>
               "it is in util-linux, or BusyBox)"
  end

  # `ls -n 9` fails as a flock that cannot lock for another reason would,
  # with a message.
  test "an error with the output of flock when it fails with one", %{tmp_dir: dir} do
    assert {:error, message} = Lock.acquire(dir, "ls")
    assert message =~ ~r"^cannot lock #{dir}/.detchi.lock \(ls: .*9.*\)$"
  end

  # `cat` reads the end of the closed pipe a moment after the port is
  # closed; only then is the lock released.
  defp acquire_soon(data_dir, tries \\ 50) do
    case Lock.acquire(data_dir) do
      {:error, "another detchi run" <> _} when tries > 0 ->
        Process.sleep(20)
        acquire_soon(data_dir, tries - 1)

      result ->
        result
    end
  end
end
