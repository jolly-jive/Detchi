defmodule Detchi.Config.Credential do
  @moduledoc """
  A named SNMP credential profile (docs/basic-design.md, 7.8).

  A v2c profile has `community`. A v3 profile has `user`, and `auth` and
  `auth_pass` for authNoPriv, plus `priv` and `priv_pass` for authPriv;
  without `auth` it is noAuthNoPriv.

  The secrets, and the v3 user name with them, are held in functions
  that return them (`new/1`, `reveal/2`), so that they stay out of every
  way a term is printed: `inspect/2`, which hides them as well, and also
  the `~p` of Erlang, which shows a function as `#Fun<...>` only. A
  credential ends up in process states, child specs and exceptions,
  which a report may print either way (docs/basic-design.md, 7.8).
  """

  @enforce_keys [:name, :version]
  defstruct [:name, :version, :community, :user, :auth, :auth_pass, :priv, :priv_pass]

  @type auth :: :md5 | :sha | :sha224 | :sha256 | :sha384 | :sha512
  @type priv :: :des | :aes128

  @typedoc "A secret, held in a function that returns it."
  @type secret :: (-> String.t())

  @type secret_field :: :community | :user | :auth_pass | :priv_pass

  @type t :: %__MODULE__{
          name: String.t(),
          version: :v2c | :v3,
          community: secret() | nil,
          user: secret() | nil,
          auth: auth() | nil,
          auth_pass: secret() | nil,
          priv: priv() | nil,
          priv_pass: secret() | nil
        }

  @secret_fields [:community, :user, :auth_pass, :priv_pass]

  @doc """
  Makes a credential of its fields, the secrets given as strings, and
  holds the secrets in functions.
  """
  @spec new(Enumerable.t()) :: t()
  def new(fields) do
    fields =
      Map.new(fields, fn
        {field, secret} when field in @secret_fields and is_binary(secret) ->
          {field, hide(secret)}

        field ->
          field
      end)

    struct!(__MODULE__, fields)
  end

  # Only the secret is in the environment of the function.
  defp hide(secret), do: fn -> secret end

  @doc "A secret of a credential, or `nil` if it has none."
  @spec reveal(t(), secret_field()) :: String.t() | nil
  def reveal(%__MODULE__{} = credential, field) when field in @secret_fields do
    case Map.fetch!(credential, field) do
      nil -> nil
      secret -> secret.()
    end
  end

  @doc "The security level of a v3 profile."
  @spec sec_level(t()) :: :noAuthNoPriv | :authNoPriv | :authPriv
  def sec_level(%__MODULE__{version: :v3, auth: nil}), do: :noAuthNoPriv
  def sec_level(%__MODULE__{version: :v3, priv: nil}), do: :authNoPriv
  def sec_level(%__MODULE__{version: :v3}), do: :authPriv

  defimpl Inspect do
    def inspect(%{version: :v2c} = credential, _opts),
      do: "#Detchi.Config.Credential<#{credential.name}, v2c, community: [redacted]>"

    def inspect(credential, _opts) do
      "#Detchi.Config.Credential<#{credential.name}, v3, " <>
        "#{Detchi.Config.Credential.sec_level(credential)}, [redacted]>"
    end
  end
end
