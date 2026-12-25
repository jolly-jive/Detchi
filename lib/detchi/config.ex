defmodule Detchi.Config do
  @moduledoc """
  The validated config (docs/basic-design.md, 7).

  `load/1` is shared by `detchi run`, `detchi check-config` and
  `detchi status`.
  """

  alias Detchi.Config.{Issue, Target, Validator, Yaml}

  @default_path "/etc/detchi/detchi.yml"

  # The form of the names of targets, probes and credential profiles
  # (docs/basic-design.md, 6.2). A target's name is also the name of its
  # directory and files (Detchi.RecordFiles).
  @name_form "[a-z0-9][a-z0-9._-]{0,62}"
  @name_re Regex.compile!("\\A#{@name_form}\\z")

  @enforce_keys [:data_dir, :retention_days, :compression, :resolve_interval_ms, :targets]
  defstruct [:data_dir, :retention_days, :compression, :resolve_interval_ms, :targets]

  @type t :: %__MODULE__{
          data_dir: String.t(),
          retention_days: pos_integer(),
          compression: :gzip | :zstd,
          resolve_interval_ms: pos_integer(),
          targets: [Target.t()]
        }

  @doc "The config file path: `DETCHI_CONFIG`, or #{@default_path}."
  @spec path() :: Path.t()
  def path do
    case System.get_env("DETCHI_CONFIG") do
      nil -> @default_path
      "" -> @default_path
      path -> path
    end
  end

  @doc """
  Reads and validates a config file. Warnings come with a valid config;
  on errors, only the errors are returned.
  """
  @spec load(Path.t()) :: {:ok, t(), [Issue.t()]} | {:error, [Issue.t()]}
  def load(path) do
    with {:ok, text} <- read(path),
         {:ok, root} <- parse(text) do
      Validator.validate(root)
    end
  end

  @doc "Whether `text` has the form of a name of a target, a probe or a credential profile."
  @spec name?(String.t()) :: boolean()
  def name?(text), do: text =~ @name_re

  @doc "The form of a name, as a regular expression to show in messages."
  @spec name_form() :: String.t()
  def name_form, do: "^#{@name_form}$"

  defp read(path) do
    case File.read(path) do
      {:ok, text} -> {:ok, text}
      {:error, errno} -> {:error, [%Issue{reason: :file_error, detail: [errno: errno]}]}
    end
  end

  defp parse(text) do
    case Yaml.parse(text) do
      {:ok, root} ->
        {:ok, root}

      {:error, {:yaml_syntax, line, column, type}} ->
        {:error, [%Issue{reason: :yaml_syntax, line: line, column: column, detail: [type: type]}]}

      {:error, {:flow_anchor, line, column}} ->
        {:error, [%Issue{reason: :flow_anchor, line: line, column: column}]}

      {:error, reason} ->
        {:error, [%Issue{reason: reason}]}
    end
  end
end
