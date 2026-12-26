defmodule Detchi.Config.Issue do
  @moduledoc """
  An error or a warning about the config file.

  An issue never holds text from the file (docs/basic-design.md, 7.1):
  `path` is made of schema keys, list indices and names that passed the
  name rule, and `detail` holds only atoms, numbers and schema keys
  chosen by Detchi. A duration in `detail` is the number of milliseconds
  Detchi took from the file, formatted again by Detchi.
  """

  alias Detchi.Config.Duration

  @enforce_keys [:reason]
  defstruct severity: :error, path: [], line: nil, column: nil, reason: nil, detail: []

  @type t :: %__MODULE__{
          severity: :error | :warning,
          path: [String.t() | non_neg_integer()],
          line: pos_integer() | nil,
          column: pos_integer() | nil,
          reason: atom(),
          detail: keyword()
        }

  @doc "Formats an issue in the style of compiler messages: `file:line:column: ...`."
  @spec format(t(), Path.t()) :: String.t()
  def format(%__MODULE__{} = issue, file) do
    location =
      case issue do
        %{line: nil} -> file
        %{line: line, column: column} -> "#{file}:#{line}:#{column}"
      end

    subject =
      case format_path(issue.path) do
        "" -> ""
        path -> path <> ": "
      end

    "#{location}: #{issue.severity}: #{subject}#{message(issue.reason, issue.detail)}"
  end

  @doc false
  def format_path(path) do
    Enum.reduce(path, "", fn
      index, acc when is_integer(index) -> "#{acc}[#{index}]"
      key, "" -> key
      key, acc -> "#{acc}.#{key}"
    end)
  end

  defp message(:file_error, detail), do: "cannot read the file (#{detail[:errno]})"
  defp message(:empty_document, _), do: "the file holds no YAML document"
  defp message(:multiple_documents, _), do: "the file must hold a single YAML document"
  defp message(:yaml_syntax, detail), do: "YAML syntax error (#{detail[:type]})"

  defp message(:flow_anchor, _),
    do:
      "an anchor on a [...] or {...} collection is not supported; write the collection in block style"

  defp message(:unknown_key, _), do: "unknown key"
  defp message(:duplicate_key, _), do: "duplicate key"
  defp message(:missing_key, detail), do: "missing key \"#{detail[:key]}\""
  defp message(:not_a_map, _), do: "must be a mapping"
  defp message(:not_a_list, _), do: "must be a list"
  defp message(:empty_list, _), do: "must not be empty"
  defp message(:not_a_string, _), do: "must be a non-empty string"
  defp message(:invalid_name, _), do: "must match #{Detchi.Config.name_form()}"

  defp message(:duplicate_name, detail),
    do: "duplicate name (first used on line #{detail[:line]})"

  defp message(:invalid_duration, _),
    do: "must be a positive duration with a unit (ms, s, m, h), such as \"60s\""

  defp message(:invalid_integer, _), do: "must be a positive integer"
  defp message(:invalid_port, _), do: "must be an integer from 1 to 65535"
  defp message(:invalid_value, detail), do: "must be one of: #{Enum.join(detail[:allowed], ", ")}"
  defp message(:invalid_path, _), do: "must be an absolute path"
  defp message(:invalid_host, _), do: "must be an IP address or a host name"
  defp message(:invalid_oid, _), do: "must be a numeric OID string, such as \"1.3.6.1.2.1.1.3.0\""
  defp message(:needs_key, detail), do: "needs key \"#{detail[:key]}\""
  defp message(:too_long, detail), do: "must be at most #{detail[:max]} bytes"
  defp message(:short_passphrase, detail), do: "must be at least #{detail[:min]} bytes"
  defp message(:unknown_credential, _), do: "no such credential"
  defp message(:family_mismatch, _), do: "does not match the address family of host"
  defp message(:snmp_missing, _), do: "SNMP probes need the snmp settings of the target"

  defp message(:timeout_too_long, detail) do
    text =
      "timeout (#{value(detail[:timeout_ms])}) must be shorter than " <>
        "interval (#{value(detail[:interval_ms])})"

    case detail[:probes] do
      nil -> text
      1 -> text <> "; 1 probe sets neither timeout nor interval"
      n -> text <> "; #{n} probes set neither timeout nor interval"
    end
  end

  defp message(:ntp_interval_short, detail) do
    which =
      case detail[:probes] do
        nil -> ""
        1 -> " for 1 NTP probe that sets no interval"
        n -> " for #{n} NTP probes that set no interval"
      end

    "interval is shorter than 8s#{which}; NTP servers you do not run may rate-limit or drop the queries"
  end

  # A value with a note on where it comes from, if not from where the
  # issue points.
  defp value({ms, nil}), do: Duration.format(ms)

  defp value({ms, {:defaults, key, line}}),
    do: "#{Duration.format(ms)}, from defaults.#{key} on line #{line}"

  defp value({ms, {:builtin, key}}),
    do: "#{Duration.format(ms)}, the built-in default of defaults.#{key}"
end
