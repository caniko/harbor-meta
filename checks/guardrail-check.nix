{
  pkgs,
  mkGuardrailCheck,
}: let
  file = "nested/config file";
  fixture = pkgs.runCommand "harbor-guardrail-fixture" {} ''
    mkdir -p "$out/nested"
    printf '%s\n' '-literal [value]' 'mode=enabled' 'count=42' > "$out/${file}"
  '';
  staticCheck = mkGuardrailCheck {
    inherit pkgs;
    name = "fixture-static";
    kind = "static";
    src = fixture;
    requiredFiles = [file];
    forbiddenFiles = ["nested/private"];
    mustContain = [
      {
        inherit file;
        pattern = "-literal [value]";
      }
      {
        inherit file;
        pattern = "^count=[0-9]+$";
        fixed = false;
        description = "numeric count";
      }
    ];
    mustNotContain = [
      {
        inherit file;
        pattern = "mode=disabled";
      }
      {
        inherit file;
        pattern = "^count=[a-z]+$";
        fixed = false;
      }
    ];
  };
  contractCheck = mkGuardrailCheck {
    inherit pkgs;
    name = "fixture-contract";
    src = fixture;
    env.EXPECTED_MODE = "mode=enabled";
    nativeBuildInputs = [pkgs.hello];
    script = ''
      grep -Fxq -- "$EXPECTED_MODE" "$GUARDRAIL_SRC/${file}"
      hello --version > /dev/null
    '';
  };
  featureCheck = mkGuardrailCheck {
    inherit pkgs;
    name = "fixture-feature";
    kind = "feature";
    script = ''
      [[ ! -v GUARDRAIL_SRC ]]
    '';
  };
  rejects = args:
    !(builtins.tryEval (mkGuardrailCheck ({
        inherit pkgs;
        name = "rejected";
      }
      // args))).success;
in
  assert staticCheck.passthru.guardrailCheck
  == {
    name = "fixture-static";
    kind = "static";
    requiredFiles = [file];
    forbiddenFiles = ["nested/private"];
    hasCustomScript = false;
  };
  assert contractCheck.passthru.guardrailCheck
  == {
    name = "fixture-contract";
    kind = "contract";
    requiredFiles = [];
    forbiddenFiles = [];
    hasCustomScript = true;
  };
  assert featureCheck.passthru.guardrailCheck
  == {
    name = "fixture-feature";
    kind = "feature";
    requiredFiles = [];
    forbiddenFiles = [];
    hasCustomScript = true;
  };
  assert rejects {
    kind = "unknown";
    script = "true";
  };
  assert rejects {
    name = "";
    script = "true";
  };
  assert rejects {requiredFiles = [file];};
  assert rejects {
    src = fixture;
    requiredFiles = ["../config"];
  };
  assert rejects {
    src = fixture;
    forbiddenFiles = ["/config"];
  };
  assert rejects {
    src = fixture;
    mustNotContain = [
      {
        file = "nested/../config";
        pattern = "mode";
      }
    ];
  };
  assert rejects {};
    pkgs.linkFarm "harbor-guardrail-check-tests" [
      {
        name = "static";
        path = staticCheck;
      }
      {
        name = "contract";
        path = contractCheck;
      }
      {
        name = "feature";
        path = featureCheck;
      }
    ]
