# nix-node-build

`src`（ソース）と `depsHash`（依存関係のハッシュ）を渡すだけで、そのリポジトリのロックファイルを見て npm / pnpm / yarn のどれでもビルドする Nix 関数です。

- npm（`package-lock.json` / `npm-shrinkwrap.json`）
- pnpm（`pnpm-lock.yaml`）
- yarn classic / Yarn 1（`yarn.lock`）
- Yarn Berry / Yarn 4（`yarn.lock` + `.yarnrc.yml`）

## 使い方

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nix-node-build.url = "github:boxfish-jp/nix-node-build";
  };

  outputs = { nixpkgs, nix-node-build, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
    in {
      packages = nixpkgs.lib.genAttrs systems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = nix-node-build.lib.mkNodeApp {
            inherit pkgs;
            src = ./.;
            depsHash = "sha256-...";
          };
        });
    };
}
```

```console
$ nix build
```

自分の `pkgs` を渡さず、この flake が固定している nixpkgs で評価したい場合は `lib.${system}.mkNodeApp` も使えます。その場合は `inputs.nix-node-build.inputs.nixpkgs.follows = "nixpkgs";` を設定すると nixpkgs が二重になりません。

```nix
default = nix-node-build.lib.${system}.mkNodeApp {
  src = ./.;
  depsHash = "sha256-...";
};
```

## パッケージマネージャの決定

`packageManager` を省略すると、`src` 直下のファイルから自動判定します。

| `src` 直下のファイル | 使用するもの |
| --- | --- |
| `pnpm-lock.yaml` | pnpm |
| `yarn.lock` と `.yarnrc.yml` | Yarn Berry（Yarn 4） |
| `yarn.lock` | yarn classic（Yarn 1） |
| `package-lock.json` または `npm-shrinkwrap.json` | npm |

明示したい場合は `packageManager = "npm" | "pnpm" | "yarn" | "yarn-berry"` を渡してください。

`packageManager` を指定すると自動判定は行いません。`src` が derivation の場合、自動判定は評価時にそのソースをビルドして読むため（import from derivation）、`allow-import-from-derivation = false` の環境では `packageManager` を明示してください。

## ハッシュの取得

`depsHash` はパッケージマネージャが使う依存キャッシュのハッシュです。まず `nixpkgs.lib.fakeHash` を入れてビルドすると、正しい値がエラーに表示されます。

```nix
depsHash = nixpkgs.lib.fakeHash;
```

```console
$ nix build
...
error: hash mismatch in fixed-output derivation '...-node-deps.drv':
         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
            got:    sha256-aOCvF1XrI/iZBzc25nZ61y9nYOkaK3j1/vufrb2QlTk=
```

`got:` の値を `depsHash` に貼り付けて再ビルドしてください。pnpm / yarn / Yarn Berry でも同じ手順です。

`depsHash` は次の条件で変わります。nixpkgs を更新したら取り直してください。

- パッケージマネージャが違う（npm / pnpm / yarn でそれぞれ別のハッシュ）
- ロックファイルが変わった
- nixpkgs 側のフェッチャ実装が変わった（pnpm の `fetcherVersion` など）

## モノレポで依存キャッシュを共有する

同じ `src`（同じロックファイル）を複数のパッケージで使う場合、`mkNodeDeps` で依存キャッシュを1つだけ作り、`deps` で各アプリに注入できます。

```nix
outputs = { nixpkgs, nix-node-build, ... }:
  let
    systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
  in {
    packages = nixpkgs.lib.genAttrs systems (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        src = ./.;
        depsHash = "sha256-...";

        deps = nix-node-build.lib.mkNodeDeps {
          inherit pkgs src depsHash;
          packageManager = "pnpm";
        };

        mkApp = pname: nix-node-build.lib.mkNodeApp {
          inherit pkgs src deps pname;
          version = "v1.0.18";
        };
      in {
        cli = mkApp "cli";
        hub = mkApp "hub";
      });
  };
```

- `mkNodeDeps` は `mkNodeApp` と同じく `src` からパッケージマネージャを判定します（`packageManager` で明示も可能）
- `deps` を渡したアプリは依存をフェッチせず、その derivation をそのまま使います。`depsHash` は不要です（実際のハッシュを併用するとエラーになります。デフォルトの `lib.fakeHash` は無視されます）
- `deps` を作ったときのパッケージマネージャとアプリのパッケージマネージャが違う場合もエラーになります
- 実際に使った依存キャッシュは `passthru.deps` から取得できます

`deps` を渡さなくても、同じ `src` と `depsHash` を使うアプリ同士では依存キャッシュが自動で共有されます（フェッチ名を固定しているため）。`deps` は、アプリごとに `depsHash` を二重管理したくない場合や、`mkNodeApp` を評価せずに依存キャッシュだけを取り出したい場合に使ってください。

`lib.${system}.mkNodeDeps` も同じように使えます（`pkgs` は不要です）。

## 複数のアプリをまとめてビルドする

複数の Node アプリをまとめて管理する場合は、`mkNodeApps` を使います。

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nix-node-build.url = "github:boxfish-jp/nix-node-build";

    my-cli = {
      url = "github:some-owner/my-cli";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, nix-node-build, my-cli, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (nixpkgs.legacyPackages.${system}));

      deps =
        if builtins.pathExists ./deps.lock.json
        then builtins.fromJSON (builtins.readFile ./deps.lock.json)
        else { };

      nodePackages = {
        my-cli = {
          src = my-cli;
          version = "1.2.0";
          depsHash = deps.my-cli or (throw "deps.lock.json is missing my-cli; run nix run .#update-deps");
        };
        local-app = {
          src = ./local-app;
          depsHash = deps.local-app or (throw "deps.lock.json is missing local-app; run nix run .#update-deps");
        };
      };
    in {
      packages = forAllSystems (pkgs:
        nix-node-build.lib.${pkgs.stdenv.hostPlatform.system}.mkNodeApps {
          packages = nodePackages;
          defaults = {
            nodejs = pkgs.nodejs_22;
          };
        });

      apps = forAllSystems (pkgs: {
        update-deps = {
          type = "app";
          program = nixpkgs.lib.getExe (
            nix-node-build.lib.${pkgs.stdenv.hostPlatform.system}.mkNodeAppsDepsUpdateScript {
              packages = nodePackages;
              defaults = {
                nodejs = pkgs.nodejs_22;
              };
              output = "deps.lock.json";
            }
          );
          meta.description = "Recompute depsHash for the Node apps";
        };
      });
    };
}
```

`src` は flake input のほか、npins、`fetchFromGitHub`、ローカルパスのどれでも構いません。`mkNodeApps` は解決済みの `src` だけを受け取ります。`nodePackages.my-cli.src` は次のようにも書けます。

```nix
# npins
src = (import ./npins).my-cli;

# 自分で pin する
src = pkgs.fetchFromGitHub {
  owner = "some-owner";
  repo = "my-cli";
  rev = "0123456789abcdef0123456789abcdef01234567";
  hash = "sha256-...";
};
```

- `packages` の各エントリは `名前 -> mkNodeApp` の引数セットです。`pname` を省略するとエントリ名が使われます
- `src` は path、derivation、path-like set（`outPath` を持つ set）のいずれかです。取得方法は問いません
- `defaults` は全エントリにマージされる共通引数です（エントリ側の値が優先）
- 返り値は `名前 -> derivation` の attrset です。`lib.mkNodeApps` も使えます

### depsHash をまとめて更新する

`depsHash` は `deps.lock.json` にまとめ、`mkNodeAppsDepsUpdateScript` で更新できます。`deps.lock.json` が無い場合は `deps` を空として扱います。ビルドには各エントリの `depsHash` が必要です。

```console
$ nix flake update my-cli
$ nix run .#update-deps
$ git add deps.lock.json
$ nix build .#my-cli
```

- `deps.lock.json` は `名前 -> depsHash` の JSON です。読む側の Nix ファイルからの相対パスで `builtins.readFile ./deps.lock.json` のように指定します
- `update-deps` は `depsHash` だけを再計算します。ソースの hash は再計算しません。deps の FOD をビルドするため、未取得の `src` は取得されます
- git flake は未追跡ファイルを評価に含めないため、生成した `deps.lock.json` は `git add` してください。`.gitignore` に入れないでください
- `nix flake update` は input の ref（既定ではブランチの先頭）を進めます。最新のリリースタグを選ぶわけではありません。タグに追随したい場合は、input の URL をタグに固定して手動で更新するか、npins などを使ってください
- `deps` を直接渡すエントリは `update-deps` の対象外です

`update-deps` を実行したディレクトリが `deps.lock.json` の基準になります。flake がサブディレクトリにある場合などは、`--root` で基準ディレクトリ、`--output` で出力先を指定できます。

```console
$ nix run .#update-deps -- --root nix
$ nix run .#update-deps -- --output /path/to/deps.lock.json
```

`mkNodeAppsDepsUpdateScript` の引数:

| 引数 | デフォルト | 説明 |
| --- | --- | --- |
| `packages` | （必須） | `名前 -> mkNodeApp` の引数セット。`deps` を直接渡すエントリは対象外 |
| `defaults` | `{ }` | 全エントリにマージする共通引数。build 側と同じものを渡す |
| `name` | `"update-node-apps-deps"` | 生成するアプリの名前 |
| `output` | `"deps.lock.json"` | lock の出力先。`--root` からの相対 |

`packageManager`、`pnpm`、`npmDepsFetcherVersion`、`pnpmInstallFlags`、`pnpmWorkspaces`、`yarnBerryMissingHashes` のように deps の取得結果に効く設定は、build 側と update 側の `defaults` に同じものを渡してください。片方だけ違うと `depsHash` がずれます。

## 出力

`$out` にはビルド後のプロジェクトツリー全体（ソース、`node_modules`、ビルド成果物）が入ります。

```console
$ nix build
$ ls result
build.js  dist  node_modules  package.json  ...
```

必要なものだけを入れたい場合は `installPhase` を差し替えてください。

```nix
installPhase = ''
  runHook preInstall

  mkdir -p $out
  cp -r dist $out/dist

  runHook postInstall
'';
```

## ビルド工程を差し替える

`buildScript` は `package.json` のスクリプト名しか受け取れません。引数付きのコマンドを実行したい場合や、ビルドの前後に処理を挟みたい場合は `buildCommand` / `preBuild` / `postBuild` を使います。

```nix
nix-node-build.lib.mkNodeApp {
  inherit pkgs src depsHash;

  preBuild = ''
    for sqliteDir in node_modules/.pnpm/better-sqlite3@*/node_modules/better-sqlite3; do
      (cd "$sqliteDir" && node-gyp rebuild --release --nodedir=${pkgs.nodejs})
    done
  '';

  buildCommand = "turbo build --filter=cli";

  postBuild = ''
    rm -rf .turbo
  '';
}
```

実行順は `runHook preBuild` → `preBuild` → ビルド → `postBuild` → `runHook postBuild` です。

- `buildCommand` はシェル行としてそのまま実行されます。`npm run` などの前置は付かないので、`turbo build --filter=cli` のような引数付きコマンドや、`&&`・パイプ・リダイレクトを含む行をそのまま書けます
- `buildCommand` を指定すると `buildScript` は無視されます（`buildScript` のデフォルトは `"build"` なので、両方を指定してもエラーにはなりません）
- `preBuild` は依存のインストール後に実行されるため、`node_modules` の中のネイティブモジュールを直接再ビルドできます
- `buildCommand = null` かつ `buildScript = null` のときはビルドコマンドを実行しません（`preBuild` / `postBuild` だけを実行することもできます）
- `extraAttrs.buildPhase` を指定した場合は従来どおり `buildPhase` 全体を上書きします（`buildCommand` / `preBuild` / `postBuild` より優先されます）

## インストール工程の前後に処理を挟む

`preInstall` / `postInstall` は、`installPhase` の `runHook preInstall` / `runHook postInstall` で実行されるシェル行です。既定の `installPhase` は両方のフックを呼ぶので、そのまま指定できます。

```nix
nix-node-build.lib.mkNodeApp {
  inherit pkgs src depsHash;

  preInstall = "node scripts/generate.mjs";
  postInstall = "rm -rf $out/docs";
};
```

- `preInstall` は `$out` へのコピーの前、`postInstall` は後に実行されます
- `extraAttrs.preInstall` / `extraAttrs.postInstall` にフォールバックします（`pnpmInstallFlags` などと同じ優先順位）
- `installPhase` を差し替えた場合は、その中で `runHook preInstall` / `runHook postInstall` を呼べば同じように実行されます。呼ばなければ実行されません

## dev 依存を出力から落とす

既定の `installPhase` はビルド後のツリーを丸ごと `$out` にコピーするため、dev 依存も `$out/node_modules` に残ります。`pruneDev = true` は `preInstall` にパッケージマネージャごとの削除コマンドを追加します。

```nix
nix-node-build.lib.mkNodeApp {
  inherit pkgs src depsHash;

  pruneDev = true;
};
```

| パッケージマネージャ | 実行されるコマンド |
| --- | --- |
| npm | `npm prune --omit=dev --no-save` |
| pnpm | `pnpm prune --prod` |
| yarn | `yarn install --production=true --frozen-lockfile --offline ...` |
| Yarn Berry | `YARN_ENABLE_SCRIPTS=0 yarn workspaces focus --production` |

- ビルドは dev 依存込みで実行し、`$out` へのコピーの前にだけ削除します。`tsc` / `vite` などのビルド時ツールはそのまま使えます
- 削除するのは `node_modules` の中だけで、依存キャッシュ（`depsHash` で固定する FOD）は変わりません
- `preInstall` を自分で書いた場合は、その後に `pruneDev` のコマンドが実行されます
- `installPhase` を差し替えた場合は `runHook preInstall` を呼んでください（呼ばなければ prune も実行されません）

### 依存の取得自体を減らす

依存キャッシュはロックファイルから作られるため、npm / yarn / Yarn Berry では dev 依存も取得されます。`npm ci --omit=dev` のようなフラグはインストールにしか効かず、取得は減りません。

pnpm だけは例外で、`pnpmInstallFlags` がフェッチとインストールの両方に渡るため、`--prod` を指定すると依存キャッシュから dev 依存が消えます。`pnpmWorkspaces` も同様に、対象 workspace の依存だけを取得します。

```nix
nix-node-build.lib.mkNodeApp {
  inherit pkgs src;

  pnpmInstallFlags = [ "--prod" ];
};
```

`--prod` はインストールにも効くため、`pnpm run build` が dev 依存を必要とする場合はビルドが失敗します。取得は諦めて `pruneDev` を使ってください。

peer 依存は npm と pnpm ではロックファイルに入るため同じように取得されます（yarn 1 / Yarn Berry は自動インストールしません）。

### インストール時に dev 依存を展開しない

npm でビルドが dev 依存を必要としない場合（成果物を同梱している、`buildScript = null` で依存だけ欲しい等）は、`extraAttrs.npmInstallFlags` で `npm ci` から dev 依存を外せます。npm 専用の逃げ道です。

```nix
nix-node-build.lib.mkNodeApp {
  inherit pkgs src depsHash;

  extraAttrs.npmInstallFlags = [ "--omit=dev" ];
};
```

## meta / env / mainProgram

`meta` / `env` / `mainProgram` はトップレベル引数で指定します。

```nix
nix-node-build.lib.mkNodeApp {
  inherit pkgs src depsHash;

  meta = {
    description = "my CLI";
    homepage = "https://example.com/my-cli";
    license = pkgs.lib.licenses.mit;
  };

  env.NODE_ENV = "production";

  mainProgram = "my-cli";
}
```

- `meta` はデフォルトの `meta`（`description = "<pname> built with <manager>"`、`platforms = pkgs.nodejs.meta.platforms`）にマージされます。`meta.homepage` などを足しても `platforms` は残ります
- `env` はビルド時の環境変数です。`extraAttrs.env` より優先されます
- `mainProgram` は `meta.mainProgram` に設定されます。`meta.mainProgram` を直接書いた場合も `mainProgram` が優先されます（より具体的な指定として扱います）

`nix run .#cli` を動かすには、`installPhase` で `$out/bin/<mainProgram>` に実行ファイルを置いてください。デフォルトの `installPhase` はツリー全体を `$out` にコピーするだけで、`$out/bin/<mainProgram>` は作りません。

```nix
mainProgram = "cli";
installPhase = ''
  runHook preInstall

  mkdir -p $out/bin
  cp dist/cli.js $out/bin/cli
  chmod +x $out/bin/cli

  runHook postInstall
'';
```

## pnpm の workspace を指定する

```nix
pnpmWorkspaces = [ "packages/cli" ];
pnpmInstallFlags = [ "--ignore-scripts" ];
```

- どちらも依存のフェッチとインストール（`pnpm install`）の両方に渡されます
- 未指定（`null`）なら `extraAttrs.pnpmWorkspaces` / `extraAttrs.pnpmInstallFlags` にフォールバックし、それも無ければ `[ ]` です（実効的な既定値は `[ ]`）
- `pnpmWorkspaces = [ ];` のように空のリストを明示すると、`extraAttrs` 側の値を無視して空にできます
- `deps` を注入した場合は依存をフェッチしないため、フェッチには反映されません。フェッチに反映するには `mkNodeDeps` にも同じ値を渡してください

## オプション

| 引数 | デフォルト | 説明 |
| --- | --- | --- |
| `src` | （必須） | ソースのパス、derivation、path-like set（`outPath` を持つ set） |
| `depsHash` | `lib.fakeHash` | 依存キャッシュのハッシュ。未設定ならビルドが正しい値を教えてくれる |
| `deps` | `null` | `mkNodeDeps` が返す依存キャッシュ。指定するとフェッチせずに注入する（`depsHash` とは併用しない） |
| `packageManager` | `null`（自動判定） | `"npm"` / `"pnpm"` / `"yarn"` / `"yarn-berry"` |
| `pname` | `"node-app"` | パッケージ名 |
| `version` | `"0.0.0"` | バージョン |
| `meta` | `{ }` | デフォルトの `meta` にマージする属性（`description` / `platforms` など） |
| `env` | `{ }` | ビルド時の環境変数。`extraAttrs.env` より優先される |
| `mainProgram` | `null` | `meta.mainProgram` に設定する。指定時は `meta.mainProgram` より優先される |
| `nodejs` | `pkgs.nodejs` | 使用する Node.js |
| `pnpm` | `pkgs.pnpm` | pnpm を使う場合の pnpm パッケージ |
| `pnpmWorkspaces` | `null`（実効 `[ ]`） | pnpm の workspace。フェッチとインストールの両方に渡る |
| `pnpmInstallFlags` | `null`（実効 `[ ]`） | pnpm のインストールフラグ。フェッチとインストールの両方に渡る |
| `yarn` | `pkgs.yarn` | yarn classic を使う場合の yarn パッケージ |
| `buildScript` | `"build"` | 実行する npm script。`null` ならビルドスクリプトを実行しない。`buildCommand` を指定した場合は無視される |
| `buildCommand` | `null` | ビルド工程で実行するシェル行。指定すると `buildScript` より優先される（パッケージマネージャの `run` は前置されない） |
| `preBuild` | `""` | ビルドの直前に実行するシェル行 |
| `postBuild` | `""` | ビルドの直後に実行するシェル行 |
| `preInstall` | `null`（実効 `""`） | `$out` へのコピー前に実行するシェル行。`extraAttrs.preInstall` にフォールバックする |
| `postInstall` | `null`（実効 `""`） | `$out` へのコピー後に実行するシェル行。`extraAttrs.postInstall` にフォールバックする |
| `pruneDev` | `false` | `preInstall` に dev 依存を削除するコマンドを追加する |
| `installPhase` | ツリー全体を `$out` にコピー | インストール処理の差し替え |
| `nativeBuildInputs` | `[ ]` | ビルド時に追加する依存 |
| `buildInputs` | `[ ]` | ビルド時に追加する依存 |
| `yarnBerryMissingHashes` | `null` | Yarn Berry で `patch:` / `git:` 依存がある場合の `missing-hashes.json` |
| `extraAttrs` | `{ }` | 最後に derivation へマージする属性。`src` / `pname` / `version` / `buildPhase` などの予約属性も含めて上書きできる（`meta` / `env` / `passthru` は特別扱い） |

`buildScript = null;` を指定するとビルドスクリプトを実行しません（依存のインストールだけ行う場合など）。`buildCommand` を指定した場合は、`buildScript` の値にかかわらず `buildCommand` が実行されます。

`extraAttrs.pnpmDeps` のような依存キャッシュの直接指定も引き続き動きますが、`deps` を使う方が意図が明確です。

### extraAttrs の上書き範囲

`extraAttrs` は derivation へ最後にマージされます。そのため `src` / `pname` / `version` / `buildPhase` / `installPhase` などの予約属性も含めて、すべての属性を上書きできます。`meta` / `env` / `passthru` だけは特別扱いで、デフォルト値とトップレベル引数にマージされます（`meta` はデフォルト < `extraAttrs.meta` < トップレベル `meta`、`env` は `extraAttrs.env` < トップレベル `env`）。

何でもできる反面、`pname` や `version` を意図せず上書きして事故りやすいので、通常はトップレベル引数で指定し、`extraAttrs` は最後の逃げ道として使ってください。

## 制約・注意点

- nixpkgs 26.05 で動作確認しています。npm / yarn のフックは nixpkgs 25.05 以降を想定しています（25.05 向けの pnpm フォールバックは未検証）。
- Yarn Berry は Yarn 4 のみ対応です（nixpkgs の `yarn-berry_4` / `yarn-berry_4-fetcher` を使用）。Yarn 3 のプロジェクトは未対応です。
- pnpm は指定した nixpkgs の `pkgs.pnpm` を使います（26.05 では pnpm 11）。`package.json` の `packageManager` フィールド（例: `"packageManager": "pnpm@9.15.9"`）は無視されます。nixpkgs の `pnpmConfigHook` と `fetchPnpmDeps` が pnpm のバージョン自動切り替えを無効化しているため、ビルド中に指定バージョンの pnpm を取りに行って失敗することはありません（`tests/fixtures/pnpm` は pnpm 11 で pnpm 9.15.9 指定のプロジェクトをビルドする検証になっています）。特定の pnpm が必要な場合は `pnpm = pkgs.pnpm_XX;` を指定し、`depsHash` を取り直してください。なお、nixpkgs 26.05 では pnpm 10 が insecure 扱いのため、必要に応じて `permittedInsecurePackages` の設定が要ります。
- `src` が derivation のときの自動判定は、評価時にそのソースをビルドして読みます（import from derivation）。`allow-import-from-derivation = false` では評価できないため、`packageManager` を明示してください。
- ワークスペース（npm / pnpm / yarn workspaces）は未検証です。pnpm は `pnpmWorkspaces` と `pnpmInstallFlags` をフェッチとインストールの両方に渡します（未指定なら `extraAttrs.pnpmWorkspaces` / `extraAttrs.pnpmInstallFlags` にフォールバックします）。
- 依存キャッシュのフェッチ名は固定しています（npm: `node-deps`、pnpm: `node-deps-pnpm-deps`、yarn / Yarn Berry: `offline`）。この名前が変わると既存の依存キャッシュは一度だけ再ビルドになりますが、`depsHash` は内容ベースなので取り直す必要はありません。

## ライセンス

WTFPL（Do What The Fuck You Want To Public License）。詳細は [LICENSE](LICENSE) を参照してください。
