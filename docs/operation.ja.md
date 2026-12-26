# 運用

[English](operation.md) | 日本語

Detchi のビルド、起動、停止、見守り方です。

## 目次

- [ビルド](#ビルド)
- [コマンド](#コマンド)
- [起動](#起動)
- [停止](#停止)
- [設定の変更と更新](#設定の変更と更新)
- [ログ](#ログ)
- [動いているかの確認](#動いているかの確認)
- [Detchi が書くもの](#detchi-が書くもの)
- [コンテナで動かす](#コンテナで動かす)
- [メモリと、開けるファイルの上限](#メモリと開けるファイルの上限)
- [クラッシュダンプ](#クラッシュダンプ)

## ビルド

Detchi はソースのタグで配布し、escript(1つのファイル `detchi`)にビルドして使います。

```sh
git clone https://github.com/jolly-jive/detchi.git
cd detchi
git checkout <タグ>
mix deps.get
MIX_ENV=prod mix escript.build   # ./detchi ができる
```

- ビルドには Elixir 1.19 以上と Erlang/OTP 28 以上が要ります。
- 動かすには Erlang/OTP 28 以上が要ります。escript は ERTS を含まず、先頭の行が `#! /usr/bin/env escript` なので、`escript` が `PATH` にあること。
  - どのコマンドも、始めにこれを確かめます。Erlang/OTP が古ければ、標準エラー出力に `detchi: Erlang/OTP 28 or later is needed; this is OTP 27` を出し、終了コード 1 で終わります。
  - escript は、動かす Erlang/OTP と同じか、それより古い版(28 以上)でビルドしてください。新しい Erlang/OTP でビルドした escript は、古い版ではそもそも読み込めないことがあります。そのときは上の確かめより前に、`undefined function nil_escript:main/1` などのエラーメッセージを出して、終了コード 127 で終わります。
- `detchi run` には、`/bin/sh` と、`PATH` にある `flock` コマンド(util-linux のもの。Alpine のように BusyBox のものでもよい)も要ります。`data_dir` をロックするためです([起動](#起動)を参照)。
- Detchi が動くのは Linux だけです。

コンテナのイメージをビルドするときは、[コンテナで動かす](#コンテナで動かす)を参照してください。

## コマンド

| コマンド | |
| --- | --- |
| `detchi run` | サービスとして動き、止められるまで測定を記録します。 |
| `detchi check-config` | 設定ファイルを検査して終わります([設定](configuration.ja.md#設定の検査)を参照)。 |
| `detchi check-config --fingerprints` | 機器ごとの設定のフィンガープリントも出します。 |
| `detchi status` | 機器ごとに最後に書いた時刻を出して終わります([動いているかの確認](#動いているかの確認)を参照)。 |
| `detchi status -q` | 書かれていない機器だけを出します。 |
| `detchi --version` | 版を出します。 |
| `detchi --help` | 使い方を出します。 |

設定ファイルは `$DETCHI_CONFIG`、なければ `/etc/detchi/detchi.yml` です。

| 終了コード | |
| --- | --- |
| 0 | 成功。`detchi run` では、SIGTERM か SIGHUP で止まったとき。 |
| 1 | 誤り。設定に誤りがある、`detchi run` が起動できなかった、など。`detchi status` では、書かれていない機器があるときも。 |
| 2 | 使い方の誤り(知らないコマンドや選択肢)。 |

## 起動

`detchi run` は次のことをします。

1. 設定ファイルを読んで検査します。誤りがあれば標準エラー出力に出して、終了コード 1 で終わります。警告はログに出します。
2. ICMP の測定に要る ICMP のソケットを開けるか確かめます。開けなければ理由を標準エラー出力に出して、終了コード 1 で終わります。`net.ipv4.ping_group_range` が、動かすユーザーのグループを含む必要があります。
3. `data_dir` をロックします。2つ目の `detchi run` が同じ記録に書かないようにするためです。`data_dir` がなければ作り、`<data_dir>/.detchi.lock` のファイルを `flock` でロックします。ほかの `detchi run` がロックを持っているとき、`data_dir` やロックを作れないときは、理由を標準エラー出力に出して、終了コード 1 で終わります。同じボリュームを当てた別のコンテナにも効きます。
4. Erlang の SNMP のマネージャーのファイルを、新しく作るディレクトリ `<一時ディレクトリ>/detchi-<OS の pid>-<乱数>/`(そのユーザーだけが読めます)に書き出します。止まるときに消します。一時ディレクトリは、`TMPDIR`、`TEMP`、`TMP`、`/tmp`、最後の手段としてカレントディレクトリのうち、最初に書けるものです。どれも書けなければ、終了コード 1 で終わります。
5. 各機器のファイルに `start` の行を書き、測り始めます。

ロックは、Detchi がどう終わっても(SIGKILL でも)外れます。残ったロックのせいで起動できなくなることはありません。動いている間にロックを失ったとき(ロックを持つ Detchi の子のプロセスが殺されたとき)は、ログに出し、`stop` の行を書いて、終了コード 1 で終わります。`detchi check-config` と `detchi status` はロックを取らないので、動いている Detchi と並べて使えます。

測定の最初の回は、起動してからその測定の `interval` の間に、名前から決まる位相の時刻に来ます([設定](configuration.ja.md#probes)を参照)。

起動のときに引けないホスト名があっても、起動は止めません([設定](configuration.ja.md#host-と-family)を参照)。

機械の時計は正しく保ってください。chrony などの NTP のクライアントを動かし、起動の直後から時計が正しいように、バッテリー付きの RTC を付けることを強く勧めます。Raspberry Pi 5 には RTC があり、電源を切っている間も時刻を保つにはバッテリーが要ります。それより前の機種には RTC モジュールが要ります。行の `ts`、ファイルの日付、古いファイルの削除は、どれも壁時計に従います。時計を手で合わせたときは、Detchi を起動する前に確かめてください。`retention_days` 日より先に合わされていると、Detchi は起動のときに記録のファイルをすべて消します([記録](records.ja.md#ファイル)を参照)。

## 停止

Detchi は **SIGTERM**(`kill`、`docker stop`、`systemctl stop`)か SIGHUP で止めてください。どちらを受けても、Detchi は次のことをします。

- 応答を待っている要求は待たずに打ち切り、その行は書きません。`docker stop` の 10 秒に収まるようにするためです。
- 各機器のファイルに `stop` の行を書きます。打ち切った要求の数が `abandoned` に入ります。
- ファイルを閉じて、終了コード 0 で終わります。

SIGHUP で設定を読み直すことはありません。SIGTERM と同じく、Detchi を止めます。

SIGINT(端末での Ctrl-C)では、**`stop` の行を書かずに**その場で止まります。終了コードは 130 です。記録の上では、Detchi が落ちたのと同じに見えます。Erlang の VM は、SIGINT を Detchi に扱わせません。

## 設定の変更と更新

Detchi が設定を読むのは、起動のときだけです。変えるときは:

1. ファイルを書き換えます。
2. `detchi check-config` を動かします。誤りがあると、Detchi は起動しません。
3. Detchi を再起動します。

再起動は、記録に `stop` と `start` の行として残ります。間隔が 60 秒なら、再起動で欠けるのは1回分ほどです。

版を更新するときは、新しいタグをビルドして、同じように再起動します。先に、新しい版の `detchi check-config` で設定を検査してください。新しい版で検査が増えることがあります。また、設定を変えなくても、新しい版で設定のフィンガープリントが変わることがあります([設定](configuration.ja.md#設定を変えるとき)を参照)。

## ログ

Detchi はログを標準出力に出します。1つのメッセージが1行で、時刻とレベルが付きます。

```
00:05:48.543 [error] core1: dropping lines: cannot write /var/lib/detchi/core1/core1-2026-10-28.jsonl (eacces)
00:05:53.921 [notice] SIGTERM received - shutting down
```

ログに出るもの:

- 起動のときの、設定の警告。
- 書けなかった行や、書き込みが滞って落とした行(`dropping lines`)と、また書けるようになったこと(`writing again`)。
- 圧縮や削除ができなかった記録のファイル(後でやり直します)。
- 測定の `internal` のエラーの詳しいこと。

書けなくても Detchi は動き続けます。ディスクが空けば、そのまま続けられるようにするためです。気づくには、ログか記録(下)を見てください。

資格情報は、ログに出ません。

## 動いているかの確認

Detchi は失敗も含めて測定ごとに1行書くので、ファイルが最近書かれている機器は、測られています。

`detchi status` は、設定にある機器ごとに、これを確かめます。

```
$ detchi status
ok     core1  last 2026-10-24T01:23:45+09:00  age 12s    limit 121s
stale  sw1    last 2026-10-24T01:05:02+09:00  age 1135s  limit 121s
stale  sw2    never written                              limit 121s
```

- `last` は機器のファイルを最後に書いた時刻、`age` はそれからの経過です。0 時の直後は、前日のファイルのほうが今日のファイルより新しいことがあるので、日付の新しい2つのファイルを見ます。
- `age` が `limit` より長い機器と、一度も書かれていない機器は `stale` です。`limit` は、その機器の測定のうちいちばん短い `interval` の2倍に、いちばん長い `timeout` を足したもので、30s を下回りません。既定の値(`interval` が 60s、`timeout` が 1s)なら 121s です。
- `-q` を付けると `stale` の行だけを出します。すべての機器が `ok` なら何も出しません。
- すべての機器が `ok` なら終了コード 0 で終わります。`stale` の機器があるときと、判定できないとき(設定に誤りがある、`data_dir` の中のディレクトリが読めない)は 1 です。これらの誤りと設定の警告は、標準エラー出力に出します。`data_dir` がないのは誤りではなく、すべての機器が `never written` になります。
- 終了コードは、コンテナの `HEALTHCHECK` にそのまま使えます(0 が healthy、1 が unhealthy)。

`detchi status` は設定ファイルと `data_dir` を読むだけで、何も書きません。動いている Detchi とは通信しないので、止まった Detchi と固まった Detchi は、どちらも「書かれていない」として同じに見えます。

気をつけること:

- 設定ファイルは、いまの中身を読みます。Detchi を再起動せずに足した機器は `never written` になります。
- 壁時計が進む方に跳ぶと(RTC のない機械で chrony が時刻を合わせたときなど)、次の行が書かれるまで `stale` に見えることがあります。更新時刻が未来のファイル(時計が戻ったとき)は、いま書かれたものとして扱います。

## Detchi が書くもの

| 場所 | 書くもの |
| --- | --- |
| `data_dir` | 記録。umask によらず、ディレクトリは 0755、ファイルは 0644 で作ります。ほかのユーザーが読んでダウンロードできるようにするためです。ロックのための空のファイル `.detchi.lock`([起動](#起動)を参照)も作ります。Detchi が止まっても残します。 |
| 一時ディレクトリ | SNMP のマネージャーのファイル(数 KB)。SIGTERM か SIGHUP で止まるときに消します。ほかのシグナル(SIGINT など)で止まると、ディレクトリが残ります(止まるたびに1つずつ)。 |
| 標準出力 | ログ。 |
| 標準エラー出力 | `detchi run` を起動のときに止めた誤り、誤りがあるときの `detchi check-config` の出力、`detchi status` の誤りと警告。 |

ほかには何も書きません。PID ファイルも作らず、頼まれない限りクラッシュダンプも書きません([クラッシュダンプ](#クラッシュダンプ)を参照)。

Detchi に権限は要りません。root も、ケーパビリティも、setuid も要りません。設定ファイルを動かすユーザーが読めること、`data_dir` に書けることが要ります。

## コンテナで動かす

リリースごとに、Docker Hub に [`cayenneryo/detchi`](https://hub.docker.com/r/cayenneryo/detchi) として公開しています。amd64 と arm64(Raspberry Pi など)の両方があります。

| タグ | |
| --- | --- |
| `0.2.5` | そのリリース。 |
| `0.2` | 0.2 の最新のリリース。 |
| `latest` | 最新のリリース。 |

```sh
docker pull cayenneryo/detchi:0.2.5
```

`latest` ではなく版(`0.2.5`)で固定し、[設定の変更と更新](#設定の変更と更新)のとおりに更新してください。切り替える前に、新しいイメージで設定を検査します。

イメージは、リポジトリの `Dockerfile` からビルドしています。自分でビルドするときは:

```sh
git clone https://github.com/jolly-jive/detchi.git
cd detchi
git checkout <タグ>
docker build -t detchi .
```

`Dockerfile` は、前の段で escript をビルドし、`erlang:28-alpine` の上で動かします。どちらのイメージも複数のアーキテクチャに対応しているので、amd64 でも arm64 でも同じようにビルドできます。

このイメージは:

- ユーザー `detchi`(uid 1000、gid 1000)で `detchi run` を動かします。
- 設定を `/etc/detchi/detchi.yml` から読み、`/var/lib/detchi`(`data_dir` の既定)に書きます。
- `tzdata` を含むので、`TZ` が効きます。
- ほかのコマンドは引数で渡します(`docker run --rm cayenneryo/detchi:0.2.5 --version`)。

Compose の例です。設定と記録は `compose.yaml` のディレクトリに置きます。

```yaml
services:
  detchi:
    image: cayenneryo/detchi:0.2.5   # 自分でビルドしたなら detchi
    restart: unless-stopped
    environment:
      TZ: Asia/Tokyo
    read_only: true
    tmpfs:
      - /tmp
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    ulimits:
      nofile: 65536
    mem_limit: 512m
    memswap_limit: 512m
    volumes:
      - ./detchi.yml:/etc/detchi/detchi.yml:ro
      - ./data:/var/lib/detchi
    healthcheck:
      test: ["CMD", "detchi", "status", "-q"]
      interval: 5m
      timeout: 20s
      start_period: 30s
```

```sh
mkdir data                                    # 最初に起動する前に(下を参照)
chmod 600 detchi.yml
docker compose run --rm detchi check-config
docker compose up -d
docker compose logs -f
```

それぞれの設定の意味:

- **`TZ`**。ファイルの日付と `ts` のオフセットに使います。
- **`data_dir` のボリューム**。記録の置き場所で、uid 1000 が書ける必要があります。最初に起動する前にディレクトリを作ってください。バインドマウントのディレクトリがないと、Docker は root の持ち物として作るので、Detchi は書けず、起動のときに終わります(`detchi: cannot create /var/lib/detchi/.detchi.lock (eacces)`)。
- **設定ファイル**は、uid 1000 が読める必要があります。SNMP の資格情報を含むので、uid 1000 の持ち物で 0600 にしてください。
- **`read_only: true`** でも動きます。SNMP のマネージャーのファイルのために、`/tmp`(か `TMPDIR`)を tmpfs にしてください。
- **`security_opt: no-new-privileges:true`** と **`cap_drop: [ALL]`** でも動きます。Detchi は setuid もケーパビリティも使いません。
- **root 以外のユーザー**で動きます。Docker の既定の `net.ipv4.ping_group_range` は、どのグループにも ICMP のソケットを許しています。ほかの uid で動かすときは `user:` を書きます。その uid が設定を読め、記録を書ける必要があります。
- **`restart: unless-stopped`** なら、落ちても起動し直します。再起動の前に `detchi check-config` を動かしてください。設定に誤りがあると、コンテナは何も測らないまま起動し直しを繰り返します。
- **`ulimits: nofile`** と **`mem_limit`** / **`memswap_limit`** で、小さなホストでもコンテナを枠の中に収めます。Docker や containerd が `LimitNOFILE=infinity` で動いていると、コンテナの中で開けるファイルの上限は約 10 億になります。[メモリと、開けるファイルの上限](#メモリと開けるファイルの上限)を参照してください。512MB は十分な余裕です。Detchi の VM は1つで約 60MB です。
- **`healthcheck`**。`detchi status -q` は、すべての機器が書かれ続けていれば終了コード 0、そうでなければ 1 で終わります([動いているかの確認](#動いているかの確認)を参照)。確かめるたびに Erlang の VM を1つ起動します(Raspberry Pi 5 で約 0.5 秒、約 60MB)。そのため、例では 5 分ごとにしています。再試行の既定の 3 回と合わせて、約 15 分以内に unhealthy と表示されます。unhealthy になっても、Docker 自体はコンテナを起動し直しません。イメージ自体には `HEALTHCHECK` を入れていません。使うかは利用する側で決めてください。
- `docker stop` は SIGTERM を送ります。Detchi はその 10 秒の間に止まります。
- ログは標準出力にあります。`docker logs` や `docker compose logs` で見られます。
- Detchi は要求を送り出すだけです。ほかから接続を受けるポートは開きません。SNMP のマネージャーは、ホストのすべてのアドレスの、OS が選んだ UDP のポートで応答を受けます。受け取るのは、SNMP を測る機器のアドレスとポートから届いたものだけで、ほかから届いたものは、ログも応答もなく捨てます。

自分のイメージを使うときは、[ビルド](#ビルド)のとおりに escript をビルドし、Erlang/OTP 28 以上のイメージの上で動かしてください。Alpine なら `tzdata` のパッケージを足します。

## メモリと、開けるファイルの上限

Erlang の VM は、開けるファイルの上限(`ulimit -n`)に合わせて、ポートの表の大きさを決めます。上限は約 1 億 3400 万ポートです。`ulimit -n` が巨大だと、VM は起動するたびに、その後で何をするかによらず数 GB のメモリを取ります。

Docker や containerd が `LimitNOFILE=infinity` で動いていると(ディストリビューションによっては systemd のユニットがそうなっています)、コンテナの中の `ulimit -n` は 1073741816 になります。Detchi 0.2.0 は、そこで VM を起動するたびに約 2GB を取りました。`detchi status` も同じなので、`healthcheck` のたびに取ることになります。4GB の Raspberry Pi では、これでホストがスワップに追い込まれ、応答しなくなりました。

0.2.1 からは、escript が自分で上限を決めます(`+Q 65536`。`ulimit -n` が小さいときの VM の既定の値です)。すべてのコマンドに効き、コンテナの外で動かしても効きます。Detchi の VM は1つで約 60MB になります。Detchi が使うポートはわずかです。測定はソケットを使い、ソケットはポートではないので、機器の数はこの上限に縛られません。

コンテナの中の上限は、次のように確かめられます。

```sh
docker run --rm --entrypoint sh cayenneryo/detchi:0.2.5 -c 'ulimit -n'
```

それでも、Compose の例のとおりに `ulimits: nofile` と `mem_limit` を書いてください。コンテナの中のほかのプログラムにも同じ問題が起こりえます。また、メモリの上限があれば、1つのコンテナがホストを巻き込んで止めることはなくなります。

Erlang の VM のオプションは、環境変数でも渡せます。`ERL_FLAGS` と `ERL_ZFLAGS` は escript のオプションより後に来るので、`+Q` を変えられます。`ERL_AFLAGS` と `ERL_MAX_PORTS` は前に来るので、変えられません。`ERL_FLAGS` にほかのオプション(たとえば `+S 1`)を書いても、`+Q 65536` はそのまま残ります。

## クラッシュダンプ

Erlang の VM が落ちると、クラッシュダンプ(`erl_crash.dump`)を書くことがあります。Detchi は、既定でこれを止めています。ダンプにはプロセスのメモリが入り、設定の SNMP の community も入るためです。

落ちた原因を調べるためにダンプが要るときは、起動のときに2つの変数を設定してください。

```sh
ERL_CRASH_DUMP=/var/tmp/detchi.dump ERL_CRASH_DUMP_SECONDS=60 detchi run
```

- `ERL_CRASH_DUMP` は書き出す場所です。`ERL_CRASH_DUMP_SECONDS` は書き出しにかけてよい秒数で、`0`(Detchi の既定)なら書きません。
- ダンプの大きさは数 MB です。書けて、消えない場所に置いてください。tmpfs は、コンテナが止まると消えます。
- **ダンプには資格情報が入ります。** 調べ終わったら消し、そのまま人に渡さないでください。

ダンプがなくても、止まった理由は、止まる直前のログに出ます(`Kernel pid terminated ...` など)。
