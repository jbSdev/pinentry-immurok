{
  lib,
  stdenvNoCC,
  bash,
  shellcheck,
}:

stdenvNoCC.mkDerivation {
  pname = "pinentry-immurok";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../pinentry-immurok
      ../tests/protocol.sh
      ../tests/stubs
    ];
  };

  nativeBuildInputs = [ bash ];
  buildInputs = [ bash ];
  nativeCheckInputs = [ shellcheck ];

  # The tests run in the sandbox, which has no /usr/bin/env.
  postPatch = ''
    patchShebangs --build tests
  '';

  dontBuild = true;

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    shellcheck pinentry-immurok tests/protocol.sh tests/stubs/*
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 pinentry-immurok $out/bin/pinentry-immurok
    runHook postInstall
  '';

  # Protocol tests against the installed program, with stub imk and pinentry.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    bash tests/protocol.sh $out/bin/pinentry-immurok
    runHook postInstallCheck
  '';

  meta = {
    description = "Touch-first pinentry for gpg-agent using the immurok fingerprint key";
    homepage = "https://github.com/jbSdev/pinentry-immurok";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "pinentry-immurok";
  };
}
