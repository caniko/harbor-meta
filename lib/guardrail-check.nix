{lib}: {
  pkgs,
  name,
  src ? null,
  kind ? "contract",
  script ? "",
  requiredFiles ? [],
  forbiddenFiles ? [],
  mustContain ? [],
  mustNotContain ? [],
  nativeBuildInputs ? [],
  env ? {},
  extraMeta ? {},
}: let
  quote = lib.escapeShellArg;
  label = "guardrail ${name} (${kind})";
  hasFileChecks = requiredFiles != [] || forbiddenFiles != [] || mustContain != [] || mustNotContain != [];
  hasCustomScript = script != "";
  validPath = file:
    assert lib.assertMsg (builtins.isString file) "${label}: expected a relative file path string";
    assert lib.assertMsg (file != "" && !lib.hasPrefix "/" file && !builtins.elem ".." (lib.splitString "/" file))
    "${label}: expected a relative file path without '..' components, got ${builtins.toJSON file}"; true;
  validRule = rule:
    assert lib.assertMsg (
      builtins.isAttrs rule
      && rule ? file
      && builtins.isString (rule.pattern or null)
      && builtins.isBool (rule.fixed or true)
      && ((rule.description or null) == null || builtins.isString rule.description)
    ) "${label}: expected a content rule with file, string pattern, optional boolean fixed, and optional string description";
      validPath rule.file;
  fileArg = file: ''"$GUARDRAIL_SRC/"${quote file}'';
  renderRule = expected: {
    file,
    pattern,
    fixed ? true,
    description ? null,
  }: let
    mode =
      if fixed
      then "-Fq"
      else "-Eq";
    detail =
      "${builtins.toJSON file}: pattern ${builtins.toJSON pattern}"
      + lib.optionalString (description != null) " (${description})";
  in ''
    check_pattern ${expected} ${mode} ${fileArg file} ${quote pattern} ${quote detail}
  '';
in
  assert lib.assertMsg (builtins.isString name && name != "") "mkGuardrailCheck: name must be a non-empty string";
  assert lib.assertMsg (builtins.isString kind && builtins.elem kind ["static" "contract" "feature"])
  "mkGuardrailCheck (${name}): kind must be static, contract, or feature";
  assert lib.assertMsg (builtins.isString script) "${label}: script must be a string";
  assert lib.assertMsg (lib.all builtins.isList [requiredFiles forbiddenFiles mustContain mustNotContain])
  "${label}: file and content assertions must be lists";
  assert lib.assertMsg (!hasFileChecks || src != null) "${label}: file assertions require src";
  assert lib.assertMsg (hasFileChecks || hasCustomScript) "${label}: supply a script or at least one file assertion";
  assert lib.all validPath (requiredFiles ++ forbiddenFiles);
  assert lib.all validRule (mustContain ++ mustNotContain);
    pkgs.runCommand (lib.strings.sanitizeDerivationName "harbor-guardrail-${name}") (
      {
        inherit env;
        nativeBuildInputs = [pkgs.gnugrep pkgs.coreutils] ++ nativeBuildInputs;
        meta = extraMeta;
        passthru.guardrailCheck = {inherit name kind requiredFiles forbiddenFiles hasCustomScript;};
      }
      // lib.optionalAttrs (src != null) {GUARDRAIL_SRC = src;}
    ) ''
      set -euo pipefail

      fail() {
        printf '%s: %s\n' ${quote label} "$1" >&2
        exit 1
      }

      ${lib.optionalString (mustContain != [] || mustNotContain != []) ''
        check_pattern() {
          local expected="$1" mode="$2" file="$3" pattern="$4" detail="$5" status
          [[ -f "$file" ]] || fail "expected a regular file for $detail"
          if grep "$mode" -- "$pattern" "$file"; then
            status=0
          else
            status=$?
          fi
          if [[ "$status" -gt 1 ]]; then
            fail "grep failed (exit $status) for $detail"
          elif [[ "$status" != "$expected" ]]; then
            if [[ "$expected" == 0 ]]; then
              fail "expected a match in $detail"
            else
              fail "unexpected match in $detail"
            fi
          fi
        }
      ''}
      ${lib.concatMapStrings (file: ''
          [[ -e ${fileArg file} || -L ${fileArg file} ]] || fail ${quote "missing required path ${builtins.toJSON file}"}
        '')
        requiredFiles}
      ${lib.concatMapStrings (file: ''
          if [[ -e ${fileArg file} || -L ${fileArg file} ]]; then
            fail ${quote "found forbidden path ${builtins.toJSON file}"}
          fi
        '')
        forbiddenFiles}
      ${lib.concatMapStrings (renderRule "0") mustContain}
      ${lib.concatMapStrings (renderRule "1") mustNotContain}
      ${script}
      mkdir -p "$out"
      printf '%s\n' ${quote (builtins.toJSON {
        inherit name kind;
        status = "ok";
      })} > "$out/result"
    ''
