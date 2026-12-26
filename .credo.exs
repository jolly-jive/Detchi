# The config of Credo: its defaults, with the limits on nesting and
# complexity raised to what the code has (docs/basic-design.md, 8).
%{
  configs: [
    %{
      name: "default",
      checks: %{
        extra: [
          {Credo.Check.Refactor.Nesting, max_nesting: 4},
          {Credo.Check.Refactor.CyclomaticComplexity, max_complexity: 10}
        ]
      }
    }
  ]
}
