# Detchi 基本設計書

## 1. 目的

ネットワークのメトリックスを**収集して記録するだけ**のサービス。Linux の上で常に動き続け、ネットワーク機器の RTT と SNMP の値を測って、そのまま記録に残す。

[Koitohan](https://github.com/jolly-jive/Koitohan)(Raspberry Pi で動く、ネットワーク機器向けの小さな管理サーバ)に組み込むことを想定して作るが、Koitohan には依存しない汎用のものにする(9 節)。

### 1.1 名称

「でっち(丁稚)」。Koitohan は大阪の商家の末娘(「小いとはん」)から取った名前で、同じ商家の住人として「Koitohan と Detchi」と並べる。

丁稚奉公は厳しいものだったが、商人としての修行の場でもあり、手代、番頭、暖簾分けというキャリアパスもあった。厳しい面だけを見るのではなく、そちらの意味を込めている。いまは RTT と SNMP を書き留めるだけの丁稚だが、gNMI や NETCONF を覚えて育っていく余地がある。

綴りはヘボン式の `Detchi`。英語の `tch` はいつも /tʃ/ と読まれるので、英語話者にも「デッチ」と読める。訓令式の `Decchi` は一度選んだが、英語では `cc` が /ks/ や「デッキ」と読まれうるので改めた。README には「でっち(丁稚)」と添える。Hex.pm に同名のパッケージはない(2026-10-22 時点)。

名前の候補として、ほかに Daifukucho(大福帳。お金の印象が強いので見送り)、Tomegaki(留書)、Goyokiki(御用聞き。機器から送ってくる方式を足すと合わなくなる)、NexRecorder などを検討した。

### 1.2 NexPinger との関係

[NexPinger](https://github.com/jolly-jive/nexpinger)(同じ作者の Elixir 製 CUI。ICMP / TCP / UDP で多数のホストを監視する)を参考にする。ただし用途が違う。

- NexPinger:一時的なトラブルシューティングのための道具。宛先はその場で決まる。
- Detchi:常に測り続けて記録を残すもの。

NexPinger とは**コードを共有しない**(ライブラリ化も、Hex.pm への登録もしない)。

- NexPinger は Windows に対応する必要があるが、Detchi は Linux だけでよい。
- 必要な部分は写して、Linux だけを前提に素直に書く。

## 2. 範囲

- 測るもの
  - ICMP / TCP / UDP の RTT
  - SNMP の値
  - gNMI と NETCONF は今後の検討項目。
- 機能は**収集、記録、圧縮、データのダウンロード**だけ。
- 警告、整形、統計処理、可視化、チャートはサポートしない。必要なら、データをダウンロードして、Detchi とは別の仕組みで行ってもらう。
  - ここでの警告は、測ったデータに閾値を当てて知らせること。Detchi 自身が動いているかの判定(9.5 節)は含まない。
- 記録したデータを使う機能(整形、統計処理、可視化など)は、**別のプロジェクト、別のリポジトリ**で作る(2026-11-03 に決めた)。
  - Detchi は収集と記録だけにとどめ、データを使う機能を足さない。その別のプロジェクトのために Detchi の範囲を広げることもしない。
  - その別のプロジェクトは、Detchi の記録(6 節)を読む側の1つになる。Detchi のコードには依存せず、記録の形式(スキーマと `v`、6.1 節)だけを境目にする。
  - 名前、範囲、作り方は未定(10 節)。

## 3. 実装

- Elixir/OTP で書く。対象は Linux だけ。
- 要求する OTP は **28 以上**(zstd のため。6.3 節)。
  - どのコマンドも、始めに OTP の版を確かめる(`Detchi.CLI.main/1`。2026-12-26 に決めた)。28 より古ければ、標準エラー出力に `detchi: Erlang/OTP 28 or later is needed; this is OTP 27` を出し、終了コード 1 で止まる。`run` だけでなく全部のコマンドで行う。古い OTP で `check-config` だけは通る、という中途半端な状態を作らないため。
  - 確かめる前は、古い OTP でも `run` は起動した。2026-12-26 に、OTP 27(Elixir 1.18、`mix.exs` の要求だけ緩めた写し)でビルドして OTP 27 で動かして確かめた。ビルドは `:zstd` がないという警告だけで通る。`compression: zstd` で動かすと、Housekeeper が最初の圧縮で `:zstd.context/1` がないと落ち、再起動を繰り返して VM が止まる(終了コード 1、`.zst.part` が残る)。圧縮するファイルがなければ、翌日の最初の圧縮までこれが出ない。確かめるようにした版では、どのコマンドも上の文で止まった。
  - 確かめられるのは、escript が読み込めたときだけ。OTP 29 でビルドした escript を OTP 27 で動かすと、モジュールの読み込みで落ち(`corrupt atom table`、`undefined function nil_escript:main/1`)、`main/1` まで届かない(終了コード 127。2026-12-26 に確かめた)。新しい版でコンパイルしたコードが古い版で読み込めることは、OTP は保証していない。利用者向けの文書には、動かす OTP 以下の版でビルドするように書く。
- SNMP は OTP 標準の `snmp` アプリケーション(マネージャーの `snmpm`)を使う。v1、v2c、v3 に対応しており、外部の依存が要らない。v2c の get で動くことを確かめた(2026-10-24。5 節)。v3 の get も確かめた(2026-11-17。engine ID の発見と時刻の同期は Detchi が行う。5 節)。
- 形は **escript**(NexPinger と同じ)。1つのファイル `detchi` に、サブコマンドを持たせる。
  - `detchi run`:サービスとして動き続ける。
  - `detchi check-config`:設定を確かめる(7.9 節)。
  - `detchi status`:記録を見て稼働を確かめる(9.5 節)。
  - Mix のリリースは採らなかった。リリースの利点は ERTS を同梱できることだが、Detchi はリリースのほかの機能をほとんど使わず、むしろ切る手間が増える。
    - リリースの `start` は既定で Erlang の分散を有効にし、epmd を起動して待ち受ける(9.5 節で、待ち受ける口を増やさないと決めた)。
    - `remote`、`rpc` などの使わないコマンドが付く。
    - リリースの名前を `detchi` にすると、`bin/detchi` は Mix のスクリプトになるので、`detchi check-config` の形にするには包むスクリプトが要る。
    - 1回だけ動くコマンドは `bin/<リリース> eval` で動くこと(引数、終了コード)も確かめたが、上の理由で escript にした。
  - escript の注意(2026-10-24 に確かめた)
    - `mix.exs` の `escript:` に **`app: nil`** を書く。書かないと、escript は `main/1` の前に自分のアプリケーションを起動するので、`check-config` や `status` でも監督ツリーが動き、測定が始まってしまう。アプリケーションは `run` の中で自分で起動する(`snmpm` の設定を書き出したあと。5 節)。監督ツリーを起動しないことはテストで確かめる。
    - SIGTERM は OTP の既定の処理で `init:stop` になり、監督ツリーの子の `terminate/2` が呼ばれる(`stop` の行はここで書く。7.9 節)。終了コードは 0。
    - SIGHUP と SIGINT は、何もしなければ `stop` の行を書かずにその場で止まる(終了コード 129 と 130。2026-10-28 に確かめた)。
      - SIGHUP は、`os:set_signal(sighup, handle)` で `erl_signal_server` に渡し、足したハンドラー(`Detchi.Signals`)で `init:stop` を呼ぶ。SIGTERM と同じく、終了コード 0 で `stop` の行を書いて止まる。
      - SIGINT は同じようにできない。`os:set_signal/2` は `sigint` を受け付けず(`invalid signal name`)、SIGINT は ERTS のブレークハンドラーが扱う。escript は `+B`(既定の `+Bd`)で動くので、その場で止まる。`+Bi` なら無視、`+Bc` なら BREAK のメニューが出るだけで、どれも `init:stop` にはならない。端末で Ctrl-C を押すと `stop` の行が残らないことを、文書に書く。
    - 捕まえていない例外は終了コード 1、`System.halt/1` の値はそのまま終了コードになる。Erlang の分散と epmd は動かない。
    - 起動の時間は、開発の PC で 0.44 秒。Raspberry Pi 5 のコンテナで、`docker compose exec` を含めて 0.47 秒(2026-11-16。`detchi status -q`)。
    - 実行には Erlang/OTP 28 以上が要る(escript は ERTS を含まない)。先頭の行は `#! /usr/bin/env escript` なので、`escript` が `PATH` にあること。
    - escript は `priv` を扱えないが、Detchi は `priv` を使わない。`config/runtime.exs` も使えないが、設定は YAML と環境変数なので要らない。
  - **`erl_crash.dump` は書かない**(`ERL_CRASH_DUMP_SECONDS=0`)。
    - ダンプにはプロセスのヒープが入り、設定の資格情報(community)も入る。項は base64 で書かれるので平文の grep では見つからないが、戻せば読める(2026-10-27 に、バイナリと charlist の両方で確かめた)。資格情報をどこにも出さないという決め(7.8 節)に反する。
    - 既定では作業ディレクトリに書くが、`read_only: true`(9.1 節)の下では書けない。`/tmp` に向けても、tmpfs はコンテナが止まると消えるので、起動し直した後には残らない見込み。大きさも数 MB あり(spike で 3〜4MB)、tmpfs は RAM を使う。
    - 止まった理由は、止まる前に標準出力のログに出る(`Kernel pid terminated ...` など)ので、ダンプがなくても分かる。
    - 調べるためにダンプが要るときは、利用者が `ERL_CRASH_DUMP` と `ERL_CRASH_DUMP_SECONDS` を付けて動かす。中に資格情報が入ることを、利用者向けの文書に書く。
    - 既定は、escript の `main/1` の始めに、`ERL_CRASH_DUMP_SECONDS` がなければ `0` を入れて決める(`System.put_env/2`)。VM はダンプを書くときにこの変数を読むので、起動した後に入れても効く。利用者が外から渡した値はそのまま残る。
      - `mix.exs` の `emu_args:` に `-env ERL_CRASH_DUMP_SECONDS 0` と書く案は採らなかった。`-env` は外から渡した値より勝ち、利用者がダンプを書かせられなくなる(2026-10-27 に確かめた)。
  - **ポートの上限は escript が決める**(`mix.exs` の `emu_args: "+Q 65536"`。0.2.1 から。2026-11-29 に決めた)。
    - 起きたこと:Raspberry Pi 5(4GB)で 0.2.0 を動かしていたところ、ホストがスワップに追い込まれて応答しなくなり、電源を入れ直すしかなかった(2026-11)。
      - そのホストの containerd は `LimitNOFILE=infinity` で、コンテナの中の `ulimit -n` は 1073741816 だった。
      - VM は、`+Q` がなければ、ポートの表の大きさを `ulimit -n` から決める。65536 以下なら 65536、それより大きければ 2 のべき乗に切り上げ、上限は 2^27(2026-11-29 に、手元の OTP で確かめた)。
      - そのため、VM を起動するたびに約 2GB を取った(`detchi status -q` を1回動かしただけで、cgroup の `memory.peak` が 2114MB)。healthcheck は毎分 VM を起動するので、そのたびに 2GB を取りに行った。`--ulimit nofile=65536:65536` か `+Q 65536` を付けると 56MB になった。
    - 値の根拠:Detchi が使うポートはわずかで、多く見ても数十。
      - ポートを使うのは、標準入出力、`inet_gethost`(名前解決)、`snmpm` の UDP(アドレスファミリーごとに1つ)、v3 の engine ID の発見の `gen_udp`(同時に進む機器の数だけ)、`data_dir` のロックを持つ子(1つ。下)くらい。
      - ICMP、TCP、UDP の測定は `:socket`(NIF)で、ファイルは prim_file(NIF)なので、どちらもポートを使わない。`+Q` で `:socket` の fd の数は制限されないので、機器の数は `+Q` に縛られない。
      - 65536 は、`ulimit -n` が小さいときの VM の既定の値で、0.2.0 が普段の環境で動いていた値と同じ。`+Q 1024` との差は約 1MB しかないので、絞る意味は薄い。
    - Dockerfile の `ENV ERL_FLAGS` にする案は採らなかった。
      - 利用者が `ERL_FLAGS` を指定すると、値ごと置き換わって `+Q` が消える。
      - イメージの外(systemd の `LimitNOFILE=infinity` の下で直接動かす場合、Koitohan が自分のイメージで escript をビルドする場合)では効かない。
    - 環境変数との重なり方(2026-11-29 に確かめた)
      - escript の `%%!` の行は、VM のコマンドラインの引数になる。
      - `ERL_FLAGS` と `ERL_ZFLAGS` はその後に来るので、利用者は `+Q` を変えられる。ほかのオプション(`+S 1` など)だけを書いても、`+Q` は残る。
      - `ERL_AFLAGS` と `ERL_MAX_PORTS` は前に来るので、escript の値が勝つ。
    - `--version`、`check-config`、`status`、`run` のどれも 65536 になることを、VM の中で `erlang:system_info(port_limit)` を見て確かめた。
    - `erl_child_setup`(ポートのプログラムを起動する VM の補助プログラム)には、`+Q` ではなく `ulimit -n` の値が渡る。
      - 子を起動するときに fd を閉じる処理がこの値まで回るなら、`inet_gethost` を起動するたびに CPU を使う。
      - イメージのチェック(8 節)では、ホスト名の機器を含めて `run` を動かし、CPU の時間も出す。
      - GitHub のランナー(amd64)で、`ulimit -n` が 1073741816 の下で測った(2026-11-28)。
        - ピークのメモリ:`--version` 47MB、`check-config` 49MB、`status -q` 50MB、`run`(10 秒)60MB。
        - CPU の時間:276〜324ms。`run` は 10 秒で 578ms。fd を閉じる処理で CPU を食う様子はない。
      - Raspberry Pi 5(arm64、0.2.0 で問題が起きたホスト)でも測った(2026-11-29)。
        - ピークのメモリ:`--version` 54MB、`check-config` 52MB、`status -q` 54MB、`run`(10 秒)63MB。
        - CPU の時間:376〜415ms。`run` は 10 秒で 736ms。
        - 0.2.0 は、同じホストで `status -q` を1回動かすだけで 2114MB だった。
- **同じ `data_dir` で `detchi run` を2つ動かさない**(2026-12-25 に決めた)。
  - 2つ動くと、同じファイルに両方が追記する。さらに、片方の Housekeeper が、もう片方の書いているファイルを圧縮して消したり、もう片方にしかない機器の空のディレクトリを消したりする(6.2 節、6.4 節)。起こりうるのは、Compose のプロジェクトを2つ作って同じディレクトリを当てたとき、コンテナで動いているのにホストでも escript を動かしたときなど。
  - `detchi run` は、起動のとき(ICMP のソケットを確かめた後、`snmpm` の設定を書き出す前)に `<data_dir>/.detchi.lock` のロックを取る。取れなければ、理由を標準エラー出力に出して、終了コード 1 で止まる。`<data_dir>` がなければ作り、作れなければ同じく止まる。
    - それまでは、`<data_dir>` に書けなくても起動し、Writer が書けない行をログに出していた(`dropping lines ... (eacces)`)。今は起動のときに止まる。
  - ロックは flock(2)。OTP には flock がないので、子のプロセスに持たせる(`Detchi.Lock`)。`/bin/sh` をポートで起動し、ロックのファイルを読み取りで開いて `flock -n` で取り、`cat` になってポートを読み続ける。ポートの持ち主は `detchi run` を動かすプロセス(VM が終わるまで生きる)。
    - カーネルのロックなので、VM がどう終わっても外れる。SIGKILL でも、パイプが閉じて `cat` が終わる(2026-12-25 に確かめた)。残ったロックが古いかを見分ける処理が要らない。
    - 同じファイルを開くプロセスのすべてに効く。同じボリュームを当てた別のコンテナにも、ホストで直に動かす escript にも。NFS などのネットワークのファイルシステムは考えない。
    - ロックのファイルは、止まるときにも消さない。消すと、前のファイルを開いた者と新しく作った者が別々のファイルをロックし、排他が崩れる。0644 で作り、既にあればそのまま使う(読み取りで開くので、ほかのユーザーが作ったものでもよい)。
    - `flock` は util-linux のコマンド。イメージ(Alpine)では BusyBox のものを使う。見つからなければ起動しない。排他なしで黙って動くと、排他がないのと同じなので。
      - イメージに `flock` があることは、イメージのチェック(`test/image/check-memory.sh`、8 節)で確かめる。実行の段のベースのイメージが変わって `flock` が消えると、起動しないイメージを公開してしまうため。
    - BusyBox の `flock -n` は、ほかの者が持っているときと、ほかの誤りとで終了コードが同じ(1)。そのため、`flock` が何も出さずに失敗したら「ほかの `detchi run` が使っている」、何か出したらそれを添えて「ロックできない」とする。
    - `cat` は SIGHUP、SIGINT、SIGTERM を無視する。systemd は既定でユニットのすべてのプロセスに SIGTERM を送るので、無視しないと、Detchi が `stop` の行を書き終える前に `cat` が終わり、ロックを失ったように見える。なお、ポートの子は `erl_child_setup` が新しいセッションで起動するので、端末の Ctrl-C やプロセスグループへのシグナルは、もともと届かない(2026-12-25 に確かめた)。
    - 子が終わったら(誰かが殺したとき)、ロックを失ったことをログに出し、終了コード 1 で止まる(`stop` の行は書く)。
  - 次の案は採らなかった。
    - `O_EXCL` で作るロックのファイル(PID ファイル)。SIGKILL などで残ったものを古いと見分けられない。コンテナでは PID がいつも同じ(1)で、別のコンテナの PID は見えない。
    - `<data_dir>` に置く Unix ソケット。純粋な Erlang でできるが、残ったソケットのファイルを「つながらなければ古い」とみて消す処理が要り、2つが同時に起動すると両方とも通る隙がある。記録をダウンロードする利用者(9.2 節)にもソケットが見える。
    - 抽象名前空間の Unix ソケット。死ねば外れるが、ネットワークの名前空間ごとなので、同じボリュームを当てた別のコンテナ同士(いちばん起こりそうな場合)をはじけない。
  - `detchi check-config` と `detchi status` はロックを取らない。読むだけなので、動いている Detchi と並んで動く。

### 3.1 プロセスの構成(案)

`detchi run` で動くプロセス(アクター)の構成。実装しながら見直す。残っている点は 10 節。

監督ツリー:

```mermaid
flowchart TD
  snmp["snmp アプリケーション(snmpm)<br/>Detchi より先に起動"]
  sup["Detchi.Supervisor"]
  reg["Registry<br/>機器の名前 → Writer"]
  hk["Housekeeper<br/>前日分の圧縮、保持期間の削除"]
  clk["Clock<br/>壁時計の跳びを見る"]
  tsup["Targets<br/>one_for_one"]
  t1["Target core1<br/>rest_for_one"]
  w1["Writer core1<br/>ファイル、日の切り替え、ドロップ"]
  r1["Resolver core1<br/>名前の引き直し、snmpm への登録"]
  ps1["Probes core1<br/>one_for_one"]
  p1["Probe ping"]
  p2["Probe if-uplink"]

  sup --> reg & hk & clk & tsup
  tsup --> t1
  t1 --> w1 --> r1 --> ps1
  ps1 --> p1 & p2
```

メッセージの流れ:

```mermaid
flowchart LR
  probe["Probe<br/>間隔と位相を持つ"] -. "1回ごとに起動" .-> att["Attempt(Task)<br/>送って待つ"]
  att -- "結果" --> probe
  att -- "sync_get2" --> snmpm["snmpm"]
  probe -- "測定の行" --> writer["Writer"]
  resolver["Resolver"] -- "start(同期)<br/>resolve_failed<br/>addr_changed" --> writer
  resolver -- "addr" --> ets[("ETS<br/>機器の名前 → addr")]
  ets -. "測るたびに読む" .-> probe
  clock["Clock"] -- "clock_stepped<br/>(全機器へ)" --> writer
  writer -- "閉じたファイル" --> hk["Housekeeper"]
```

- `snmp` アプリケーションは、`snmpm` の設定を書き出してから、Detchi のアプリケーションより先に起動する(3 節、5 節)。Detchi の監督ツリーの外にある。
  - タイムアウトの後に届いた応答を捨てる user のモジュール(`handle_pdu/4`。5 節)は、Detchi のプロセスではなく、`snmpm` のプロセスの中で呼ばれる。
  - **`snmpm` が落ちたら、VM ごと止める。** マネージャーを `restart_type` が `permanent` で起動し、`snmp` と `detchi` のアプリケーションを `:permanent` で起動する。止まった後は、`restart: unless-stopped`(9.1 節)などの外の仕組みに起動し直してもらう。
    - `snmpm` の監督は `one_for_all` で再起動の上限が 0 なので、`snmpm_config` が落ちると、マネージャーの監督ごと消える(2026-10-27 に確かめた。`snmpm_server` だけが落ちたときは起動し直し、登録も残った)。マネージャーの既定の `restart_type` は `transient` で、そのときは `snmp` のアプリケーションは動いたままになり、その後の `sync_get2` はずっと `{noproc, ...}` で exit する。測れないまま記録だけが書かれ続け、`detchi status` でも気づけない。
    - `restart_type` を `permanent` にすると `snmp` のアプリケーションが止まり、`snmp` を `:permanent` で起動していれば VM が止まる(`Kernel pid terminated (application_controller) ("{application_terminated,snmp,shutdown}")`、終了コード 1。確かめた)。
    - マネージャーの監督を起動し直して、user と機器を登録し直す案は採らなかった。登録は `snmpm_config` の ETS にあり、一緒に消えるので、登録し直す者と時を決める仕組みが要る。起きることはまずないので、VM ごと起動し直すほうが単純。
    - 同じ理由で、`detchi` のアプリケーションも `:permanent` で起動する。既定の `:temporary` では、Detchi の監督の木がまるごと落ちても、`detchi run` は `Process.sleep(:infinity)` で待ったまま VM が残る。
- **機器ごとに Writer を1つ置く。** 機器のファイルに書くのは Writer だけ。
  - 出来事の行を機器ごとのファイルに書き、背圧によるドロップも機器ごとの書き込みで起きる(6.1 節)ので、それに合わせた。
  - 日の切り替え、前日のファイルを開いておくこと、`file_opened` の行(6.2 節)も Writer が受け持つ。前日のファイルを閉じたら Housekeeper に知らせる。
  - Writer が自分で書く行は `start`、`file_opened`、`stop`、`dropped`。`resolve_failed` と `addr_changed` は Resolver から、`clock_stepped` は Clock から受け、Writer が受け取った時刻を `ts` にする。`file_opened` に書くアドレスのために、Writer は `start` と `addr_changed` で使っているアドレスを覚えておく。
  - 書けなかった行(ディスクが一杯、権限がない、など)は落として数える。次に書けたとき、その行の前に `dropped` の行を書く。ファイルを開くのは書くたびに試し直す。落とし始めたときと、書けるようになったときに、標準出力のログに1行ずつ出す。
  - **背圧:Writer のメールボックスに 1000 通以上たまっていたら、Probe は測定の行を送らずに落とす。** ディスクが誤りを返さずに詰まると、Writer は書き込みで止まり、メールボックスが際限なく伸びるため(2026-12-24 に入れた)。
    - 判断は送る側(Probe)で、送る前に `Process.info(pid, :message_queue_len)` を見る。Writer は詰まると自分のメールボックスを捌けないので、Writer の中では判断できない。
    - 1000 通は、詰まっていない Writer なら1通をマイクロ秒の単位で捌くので、書き込みが止まったときにしか届かない長さ。1行はメモリーで ICMP が約 300 バイト、10 個の OID の SNMP が約 3KB(2026-12-24 に `:erts_debug.flat_size/1` で測った)なので、機器ごとに数 MB で止まる。
    - 落とした行は、Probe が自分で数える(数、`ts` の最小と最大)。次に送れた行に添えて Writer に渡し、Writer は自分が書けなかった行の数に足して、1つの `dropped` の行に書く。Probe が止まるときは、`abandoned` の call で渡す。止まるのが落ちたせいでも渡す(Writer は動き続けるので)。
    - 数を Writer が持つ `atomics` に送る側が足す案は採らなかった。数と `first_ts`、`last_ts` を別々のスロットで出し入れするので、Writer が読んで 0 に戻す間に Probe が足すと、数と範囲が食い違う。Probe ごとに持てば、競合がない。Probe が落ちても、`terminate` で渡すので失われない。失われるのは、Writer が落ちたとき(メールボックスと一緒に消える。新しい `start` が空白を説明する)と、Probe が `terminate` を通らずに殺されたときだけ。
    - 対象は測定の行だけ。出来事の行(`resolve_failed`、`addr_changed`、`clock_stepped`)と `start` は、数が少なく、落とすと空白の説明が失われるので、そのまま送る。
    - 落とし始めたときに、Probe が標準出力のログに1行出す(`core1/ping: dropping lines: ...`)。書けるようになったときのログは、Writer が `dropped` を書いたときの1行(上)で兼ねる。Writer が自分で書けずに落とし始めたときのログは、Probe から渡された数があっても出す。
  - 打ち切った要求の数(`stop` の `abandoned`)は、Probe が止まるときに同期の call で Writer に足す。cast にしないのは、Writer が止まる前に確実に届くように。`start` を書くと 0 に戻す。
  - **Writer が落ちて起動し直したときは、もう一度 `start` を書く。** `rest_for_one` で Resolver も起動し直し、最初の名前解決の結果を `start` として渡すので、何もしなくてもそうなる。前の Writer の `stop` はないので、クラッシュや電源断と同じく、その前の空白は止まっていたと読める。Resolver だけが落ちたときも `start` が増えるが、測定が始まり直したことを表すので、それでよい。
- **機器の中は `rest_for_one` で、Writer、Resolver、Probes の順に並べる。**
  - Resolver と Probe は Writer に書かせるので、Writer が先に要る。Probe は Resolver のアドレスを使う。
  - 止まるときは逆の順になるので、Probe が先に止まり、結果を待たずに打ち切った要求の数を Writer に渡す。最後に Writer が `stop` の行(`abandoned`)を書いてファイルを閉じる(7.9 節)。
  - Probe は、互いに巻き込まないように、1段下の `one_for_one` の監督の下に置く。
- **Resolver も機器ごとに1つ置く。** `host` が IP アドレスでも置き、アドレスを持つだけにする(機器による違いを Probe に見せない)。
  - アドレスが変わったら、`snmpm` に機器を登録し直す(`snmpm:register_agent/3` はアドレスで登録するため。5 節)。
    - 登録してから表に入れる。SNMP の Probe が、まだ登録していないアドレスで `sync_get2` しないように。
    - **登録は、いつも前の登録を消してから行う**(`unregister_agent` してから `register_agent`。前の登録がなければ、`unregister_agent` は `{error, not_found}` を返すだけなので、それは無視する)。最初の起動、Resolver の起動し直し、アドレスが変わったときを、同じ処理で扱う。
      - `snmpm:update_agent_info/4` でアドレスを差し替える案は採らなかった。差し替えた後も新しいアドレスへ送れるが、`snmpm` がアドレスから機器の名前を引く表(`{Domain, Address, target_name}`)は古いアドレスのまま残り、新しいアドレスの分は足されない(2026-10-27 に確かめた)。v2c の応答は要求の ID で照合するので困らないが、v3 の engine ID の確かめ(`snmpm_config:is_known_engine_id/3`)はこの表を引く。
      - 消してから登録するまでの間に `sync_get2` すると `{error, not_found}` が返る(その回は `internal` の行になる)。間はマイクロ秒の単位なので、受け入れる。すでに送った要求は、間をまたいでも応答を受け取れる(要求の ID で照合するため。応答を遅らせる中継を挟んで確かめた)。ただし、受信のフィルター(5 節)があるので、アドレスが変わったときの前のアドレスからの応答は捨てられ、その回は `timeout` になる。
      - Resolver が落ちて起動し直しても、`snmpm` には前の登録が残っている。そのまま `register_agent` すると `{error, {already_registered, 名前}}` が返り、それを失敗とすると、Resolver は起動し直すたびに落ちて、機器の監督ごと止まる(SNMP 以外の測定も止まる)。
      - `already_registered` を成功とみなして前の登録を使う案は採らなかった。起動し直したときの名前解決でアドレスが変わっていれば(ラウンドロビンの DNS など)、`snmpm` は前のアドレスへ送り続け、行の `addr` とずれる。
      - 下の表に前のアドレスが残ることを受け入れたのとは別の話。表は残っても測った値が正しいが、登録は残っていると起動できない。
- **Probe はアドレスを ETS から読む。** システム全体で1つの表に、機器の名前ごとに、使うアドレスか、一度も引けていないこと(`{:unresolved, errno}`)を入れる。
  - 書くのは Resolver だけで、Probe は測るたびに読む。Probe は Resolver に call しないので、Resolver が名前解決で待っている間も Probe は止まらない。Resolver が Probe の pid を知る必要もない。
  - 引き直しに失敗しても、表のアドレスは書き換えない(前のアドレスで測り続ける。7.6 節)。`{:unresolved, errno}` になるのは、起動してから一度も引けていないときだけ。引けなかった理由は `resolve_failed` の行に書く。
  - 一度も引けていない間は、再試行で失敗するたびに `{:unresolved, errno}` を新しい errno で書き直す(`nxdomain` が `timeout` に変わった、など)。Probe の行の `errno` が、いちばん新しい理由になるように。
  - 表は、落ちないプロセスが持つ(`Application.start/2` で作る)。Resolver が起動し直しても消えない。
- **`start` の行は、どの測定の行よりも先に来るようにする。**
  - Resolver は、最初の名前解決を `init` ではなく `handle_continue` で行う。引けない機器が、ほかの機器の起動を待たせないように。
  - 最初の結果が出たら(引けなくても)、Resolver は Writer に同期の call で `start`(その時点のアドレス。引けていなければなし)を渡し、Writer が `start` の行を書いて返してから、表に入れる。
  - Probe は、表に機器がまだなければ、その回は測らず、行も書かない。
  - こうすると、`start` の行が先に来ることが、メッセージの届く順に頼らずに決まる。起動のときに測らないのは、最初の名前解決が終わるまでだけ。
  - **例外は、動いている途中で Writer か Resolver が落ちたとき。** このときは、新しい `start` の前に測定の行が数行来ることがある。
    - 監督は Writer、Resolver、Probe を起動し直すが、表には落ちる前のアドレスが残っている。そのため、新しい Probe は、新しい `start` を待たずに、そのアドレスで測り始める。
    - その測定の行は、落ちる前と同じ版、同じ設定で測ったもので、アドレスも行に書いてある。前の `start` の続きとして読めばよい。
    - Resolver が起動するときに表から自分の行を消せば防げる。ただ、起きるのは落ちたときだけで、測った値も正しいので、そこまではしない。
  - 引き直しの結果(`resolve_failed`、`addr_changed`)は cast でよい。測定の行と前後してもかまわない。
- **Probe(測定ごとに1つ)と Attempt(1回の要求ごとに1つ)を分ける。**
  - Probe は、間隔と測る時刻の分散(7.5 節)を受け持ち、待たない。送って待つのは Attempt(`Task`)で、`recv` や `sync_get2` で待っている間も、Probe の時刻の管理が止まらない。
  - `timeout` は `interval` より短い(7.3 節)ので、待っている Attempt は Probe ごとに多くて1つ。打ち切った数は、Attempt が残っている Probe の数になる。
  - Attempt は `Task.async` で起動する(Probe とリンクする)。Probe は exit を捕まえ、止まるときの `terminate/2` で、残っている Attempt を殺し、`abandoned` に 1 を足す。Attempt が持つソケットは、Attempt が死ぬと閉じる。
  - 測る時刻が来たときに前の Attempt が残っていれば、その回は飛ばす(ふだんは `timeout` < `interval` なので起きない)。
  - 念のため、Probe の側でも `timeout` に 1 秒を足した時間を過ぎた Attempt は殺し、`reason` が `internal` の行を書く。Attempt は自分で `timeout` を守るので、これは Attempt が詰まったときのためのもの。
  - Attempt が例外で落ちたときも、`internal` の行を書き、詳しいことはログにだけ出す。Probe は落ちない。Probe が落ち続けて `Probes` の再起動の上限を超えると、機器の監督ごと起動し直して `start` が増えるが、Attempt の失敗では Probe は落ちないので、上限は既定のままにする。
  - `ts` は Attempt が送る直前に壁時計で取り、RTT は単調な時計で、送る直前から受け取った直後までを測る(BEAM の中の時計。カーネルの受信時刻を使う案は 10 節)。
    - ICMP と UDP では、connect と `socket:sockname/1` の後、send の直前。TCP では connect の直前(connect が SYN を送る)。SNMP では `sync_get2` を呼ぶ直前(5 節)。
    - 送る前に失敗したとき(ICMP と UDP の connect が `enetunreach` を返したときなど)は、何も送っていないので、`ts` はその呼び出しの直前の時刻にする。
  - 名前を一度も引けていない機器(表が `{:unresolved, errno}`)では、Attempt を起動せず、Probe が `reason` が `resolve` の行を書く。
- **Housekeeper はシステム全体で1つ。** Raspberry Pi で圧縮が一度に重ならないように。
  - 起動のときの片付け(過ぎた日の `.jsonl` の圧縮、`.part` の削除。6.2 節)と、保持期間を過ぎたものの削除(6.4 節)も受け持つ。
  - 頼まれた仕事は、届いた順に1つずつ行う。Writer からは cast で受ける。
  - 上の監督では、Registry の次、Targets より前に置く。名前で登録する前に Writer が cast すると、黙って消えるため。
  - **Writer は起動のとき(`init`)に、その機器の、起動した日より前の `.jsonl` の圧縮を Housekeeper に頼む。** Writer は起動した日より前の行を書かない(6.2 節)ので、その境は Writer が知っている。
    - 閉じたファイルの知らせ(`file_closed`)だけでは、取りこぼしがある。Writer が前日のファイルを開いておく間に落ちると、知らせが来ない。Housekeeper が落ちると、メールボックスにあった知らせが消える。どちらも、起動し直した Writer の頼みで拾える。
    - Housekeeper が自分の「今日」で境を決めると、壁時計が戻ったときに、Writer がまだ書く日のファイルを圧縮しうる。Writer の起動した日を使えば、そうならない。
    - 起動のときの全体の走査は、設定にない機器(Writer がいない)の分を拾うために残す。
  - プロセスの優先度を `low` にする。RTT は BEAM の中の時計で測るので、圧縮で scheduler が埋まると RTT に遅れが乗るため。
  - 止まるときに圧縮の途中なら、shutdown のタイムアウトで kill されてよい。残った `.part` は、次の起動のときに消してやり直す(6.2 節)。
- **Clock もシステム全体で1つ。** 壁時計が跳んだら、Registry で全機器の Writer を引き、`clock_stepped` の行(6.1 節)を書かせる。
  - 1 秒ごとに、壁時計と単調な時計の差(`System.os_time - System.monotonic_time`)を取り、前の回の差と比べる。違いの絶対値が 1 秒以上なら、その違いを `offset_us` にして書かせる。
    - 最初の差ではなく前の回の差と比べるので、chrony が少しずつ寄せる分は積み上がらない。Linux の `CLOCK_MONOTONIC` は寄せる調整に一緒について動くので、そもそも差にはほとんど出ない。
    - 1 秒より短い間に跳んで戻ったものは見えない。その間の `ts` はずれるが、記録には残らない。割り切る。
  - `erlang:monitor(time_offset, clock_service)` は使わない。VM の時間のオフセットは、OS の壁時計に遅れて寄るだけなので(2026-10-27 に WSL2、OTP 29 の `multi_time_warp` で確かめた)。
    - 壁時計がステップしても、オフセットとその知らせはすぐには動かなかった。動いたのは 16 秒後で、2 回目は 30 秒以上待っても来なかった。
    - `ts` は `System.os_time`(`CLOCK_REALTIME` を直に読む)で取るので、跳んだ瞬間に跳ぶ。知らせが来るころには遅い。
  - WSL2 では、`date -s` で跳ばした時計を、Hyper-V の時刻合わせが 0.4〜0.5 秒で戻した(ジャーナルで確かめた)。1 秒ごとの比較には、戻したときの残り(0.14 秒、0.21 秒)だけが見え、閾値より小さいので書かない。跳んだままになる場合はこの環境では試せないので、テストで時計を注入して確かめ、実機では Koitohan に組み込むときに確かめる。
- **Registry に登録するのは Writer だけ。** キーは機器の名前。Resolver や Probe を pid で引く者はいない(Probe はアドレスを ETS から読む)。Housekeeper と Clock は、1つずつなので名前を固定する。
  - Resolver と Probe には、Writer の pid ではなく、Registry を通した名前(`{:via, Registry, ...}`)を渡す。機器の子の定義は、起動する前に組むので、その時点では pid がない。名前なら、Writer が起動し直して pid が変わっても使える。
  - 起動し直した Writer は、古い登録が消える前でも、同じ名前で登録できる(Elixir の `Registry` は、登録している pid が死んでいれば消して登録し直す。2026-10-26 にテストで確かめた)。
  - 上の監督は `one_for_one` のままにし、Registry を先頭に置く。Registry が落ちて起動し直すと登録はすべて消えるが、登録した Writer は Registry とリンクしているので、その知らせを受けて止まる。機器の監督が起動し直し、Writer は登録し直す(テストで確かめた)。`rest_for_one` にすると、Housekeeper が落ちたときに機器まで巻き込むので、採らなかった。Registry が落ちることは、まずない。
  - Registry の値でもアドレスは持てる(`Registry.update_value`)が、使わない。登録はそのプロセスと一緒に消えるので、表を Resolver の再起動より長く残すという決め(上)に合わない。
- **機器の監督(Targets)の子は、起動のときの設定で決まる。** 設定を変えたら再起動する(7.9 節)ので、`DynamicSupervisor` は要らない。

## 4. 測り方(RTT)

- ICMP は、権限の要らない ICMP のソケット(datagram socket)を使う。Docker の既定の `net.ipv4.ping_group_range` で動く。
  - **1回ごとにソケットを開き**、宛先に connect して、送って、受けて、閉じる(NexPinger と同じ)。Echo の識別子はカーネルがソケットごとに振り(ソケットのポート番号)、その識別子の応答だけを渡すので、前の回の遅れた応答が混ざらない。`IP_RECVERR` の誤りも、connect した宛先のものだけが来る。60 秒の間隔なら、開け閉めの重さは問題にならない。
  - 識別子と checksum は、カーネルが書き換える。ICMPv6 だけでなく ICMPv4 でも、checksum を 0 のまま送れば応答が返った(2026-10-26 に確かめた)。Detchi は checksum を計算しない。
  - 系列番号はランダム、データは 32 バイトのランダムなバイト列(NexPinger と同じ)。受けた応答の type、系列番号、データが送ったものと合うものだけを応答とし、合わないものは読み捨てて待ち続ける。データの大きさは設定の項目にしない。
  - TTL(hop limit)、DF、TOS は OS の既定のまま。TTL はテストのときだけ変えられる口を置く(Time Exceeded を手元で起こすため)。
  - 送るときに errno が返ったとき(手元に経路がない `enetunreach` など)は、`reason` が `errno` の行にする。`econnrefused` は `refused`、`ehostunreach`、`enetunreach`、`ehostdown`、`enetdown`、`eperm` は `unreachable`、ほかは `internal`(errno はログに出す)。ただし、send が失敗したときも誤りのキューを読み、ICMP の誤りがあれば、受信のとき(下)と同じく `reason` が `icmp` の行にする。
  - **手元のファイアウォール**(Detchi のホストかコンテナの、nftables の OUTPUT など)に止められたとき。Koitohan は行き先を `DEVICE_NETWORKS` に絞る予定(9.3 節)なので、その外を測定に入れると起きる。
    - 2026-12-26 に、ICMP、TCP、UDP の IPv4 と IPv6 で確かめた。手元の WSL2(カーネル 6.18)では、ユーザーの名前空間(`unshare -rn`)にダミーのインターフェースを作って、ラズパイ(6.18.65)では、0.2.3 のイメージの使い捨てのコンテナ(`--cap-add NET_ADMIN`)に veth を作って、その中で規則を入れた。下の結果は両方で同じ。
    - `drop`:ICMPv4 と UDP(v4、v6)は、send がすぐに `eperm` を返す。誤りのキューは空。ICMPv6 は send が成功して `timeout` になる(ping のソケットの IPv6 の送信は、失敗を呼び出し元に返さないと見られる)。TCP は、connect が SYN を送り直し続けて `timeout` になる(10 秒待っても `eperm` は返らなかった)。
    - `reject with icmpx admin-prohibited`:ICMPv4 と UDP(v4、v6)は、send がすぐに `eperm` を返し、そのときには誤りのキューに自分からの ICMP(ICMPv4 は type 3 code 13、ICMPv6 は type 1 code 1)が入っている。ICMPv6 は受信が `eacces`、TCP は connect が `ehostunreach`(IPv6 は `eacces`)を返し、誤りのキューに同じ ICMP が入っている。
    - `reject with tcp reset`(TCP だけ):`econnrefused` で `refused`(`rtt_us` は約 100µs)。宛先からの RST と区別できない。
    - `eperm` は send でだけ返り、connect では返らなかった。
  - 0.2.3 までは、`eperm` が `internal` になり、send が失敗したときは誤りのキューを読まなかった。そのため `drop` でも `reject` でも、ICMPv4 と UDP の行は `internal` になり、1回ごとにログに `[error]` が2つ(Task の異常終了と `attempt failed`)出ていた。
    - `eperm` は、`status` を `error` にする案もあったが、`unreachable` にした(2026-12-26)。`drop` と `reject` のどちらで止めても、`status` がそろうため。手元で止めたことは、`errno` が `eperm` であることか、`from` が自分のアドレスであることで分かる。
    - send の失敗で誤りのキューを読むので、`reject` なら、ICMP、TCP、UDP のどれも `reason` が `icmp` の `unreachable`(`from` は自分。6.1 節の決めどおり `rtt_us` は付けない)にそろう。
    - ただし、ICMP の誤りを作る速さにはカーネル全体の上限(`net.ipv4.icmp_msgs_per_sec` が既定で毎秒 1000、`icmp_msgs_burst` が 50)があり、超えると ICMP が作られず、`errno` が `eperm` の `unreachable` になる。手元の WSL2 で、間を空けずに 200 回送ると、ICMPv4 で 142 回、UDP で 185 回がそうなった(IPv6 は 200 回とも `icmp`)。10 ms ずつ空けると、200 回とも `icmp` だった(読むのが間に合わないのではない)。測定の頻度では、まず起きない。どちらでも `unreachable` なので、受け入れる。
    - `drop` の ICMPv6 と TCP は、宛先が応答しないのと区別できない(`timeout`)。`reject with tcp reset` も、宛先の RST と区別できない。どちらも直す手段がないので、受け入れて、利用者向けの文書(`docs/records.md`)に書く。
    - send の失敗で誤りのキューを読む経路は、ファイアウォールの規則がないと起きないので、テストにしない(root か名前空間が要る)。`errno` の振り分けは、`test/detchi/net_error_test.exs` で確かめる。
  - **`detchi run` は、起動のときに ICMP のソケットを開けるか確かめ、開けなければ起動しない**(標準エラー出力に理由を出し、終了コード 1)。`ping_group_range` の外で動かすと、すべての ICMP の行が失敗になり、記録が書かれ続けるので `detchi status` でも気づけないため。確かめるのは、ICMP の測定がある機器が使うアドレスの族だけ。`family` が `ipv6` の機器と `host` が IPv6 のアドレスの機器は IPv6、ほかは IPv4(`auto` は A を先に引くので IPv4。AAAA だけの名前で IPv6 が開けなければ、その行は `internal` になる)。起動したあとで開けなくなったら、`internal` の行を書く。
- ICMP、TCP、UDP のソケットには、いつも `IP_RECVERR`(IPv6 は `IPV6_RECVERR`)を付ける。
  - 付けないと、Linux は ICMP の誤りのうち「致命的」とするもの(Port Unreachable など)しかソケットに伝えない。Time Exceeded や、ルーターがよく返す Host Unreachable、Net Unreachable は伝わらず、`timeout` として記録されてしまう(2026-10-24 に、ICMP、ICMPv6、UDP のソケットで確かめた)。
  - 付ければ、受信がすぐに errno(`ehostunreach` など)を返し、誤りのキュー(`MSG_ERRQUEUE`)から ICMP の type と code、返してきたアドレスが取れる。記録の形は 6.1 節の `reason` が `icmp` のもの。
  - 誤りのキューの読み方:OTP の `socket:recvmsg/5` に `[errqueue]` を渡すと、制御メッセージ(`ctrl`)に `recverr` が入る。type と code は、OTP が名前に直したもの(`time_exceeded` など。知らない値は数値のまま)ではなく、生のバイト列(`struct sock_extended_err`)から数値で読む。
  - 手元で ARP が引けないときは、約 3 秒後にカーネルが自分で Host Unreachable を作る。そのとき、返してきたアドレスは自分のアドレスになる。
  - 読み方は ICMP、TCP、UDP で同じなので、1つのモジュール(`Detchi.NetError`)にまとめた。
- UDP は NexPinger に準じる(4.1 節)。TCP は 4.2 節。

### 4.1 UDP

**NexPinger v1.4.0 の動作に合わせた。** コードは共有しないので、定義をここに書く(NexPinger の `lib/nexpinger/udp_probe.ex`。2026-10-24 時点の main でも、UDP の測り方は v1.4.0 から変わっていない)。

- **確実に応答が期待できる要求だけ**を送る。設定の `service` で選び、ポートの既定はサービスの標準のポート(7.2 節)。

  | `service` | ポートの既定 | 送る要求 |
  | --- | --- | --- |
  | `dns` | 53 | `. SOA` の問い合わせ。RD=0、EDNS なし。17 バイト。 |
  | `ntp` | 123 | NTPv4 のクライアントの要求(mode 3)。48 バイト。 |
  | `quic` | 443 | 予約された版(`0x1a2a3a4a`)の long header の Initial。1200 バイトまで埋める。 |

- 要求の中身(バイト列)
  - `dns`:ヘッダーは、ID(乱数 16 ビット)、フラグはすべて 0(QR=0、OPCODE=0、RD=0)、QDCOUNT=1、ほかの数は 0。質問は、ルートの名前(`0x00`)、QTYPE=6(SOA)、QCLASS=1(IN)。
    - SOA は応答が小さい(`. NS` はルートサーバー 13 個とグルーで 512 バイトを埋める)。TXT も小さいが、トンネリングの検知に引っかかりやすい。
    - RD=0 なので、リゾルバーは再帰せず、キャッシュから答えるか断る。RTT にリゾルバーの再帰の時間が入らない。
    - EDNS を付けないので、応答は 512 バイトに収まり、断片化しない。
  - `ntp`:先頭のバイトが `0x23`(LI=0、VN=4、Mode=3)、続く 39 バイトが 0、最後の 8 バイト(Transmit Timestamp)が乱数。Transmit Timestamp が 0 の要求を捨てるサーバーがあるため。
  - `quic`:先頭のバイトが `0xC0`(long header、Initial)、版が `0x1a2a3a4a`、DCID の長さ 8 と乱数 8 バイト、SCID の長さ 8 と乱数 8 バイト、残りは 0 で埋めて全体を 1200 バイトにする。
    - 版は RFC 9000 の 15 節で予約された形(`0x?a?a?a?a`)なので、サーバーは対応しておらず、Version Negotiation を返す。暗号の処理は要らない。
    - 1200 バイトより小さい Initial は、サーバーが捨てる(RFC 9000 の 14.1 節)。
  - 公開のサーバーに1回ずつ送り、応答が返ることを確かめた(2026-10-27)。テストには入れない(外部のサーバーに頼り、NTP には間隔の制限もあるため)。
    - `dns`:8.8.8.8 と 1.1.1.1。8.8.8.8 の応答は 92 バイト、RCODE は 0。
    - `ntp`:ntp.nict.jp と time.cloudflare.com。ntp.nict.jp の応答は 48 バイト、mode 4、stratum 1。
    - `quic`:1.1.1.1 と www.google.com。どちらも版が 0 の Version Negotiation(27 バイトと 35 バイト)。
- 送り方
  - 測るたびに新しいソケットを開き、宛先(`addr` と `port`)に connect してから送る。OS がほかの送り元からの datagram を捨てる。また、前の回への遅れた応答が、次の回の応答と取り違えられることがない。
  - ソケットには `IP_RECVERR` / `IPV6_RECVERR` を付ける(4 節)。**ここは NexPinger v1.4.0 と違う。** NexPinger は付けていないので、ルーターが Host Unreachable や Time Exceeded を返しても `timeout` になる。
  - 再送しない(SNMP と同じ。7.4 節)。
- 成功の条件
  - **宛先から UDP の応答が何か1つ返れば `ok`。中身は確かめない。** 目的は届くかを測ることなので、DNS の NXDOMAIN や REFUSED、NTP の Kiss-o'-Death、壊れた応答も `ok`。DNS の ID も照合しない(connect したソケットに、その回だけ開いているため)。
  - `timeout` の間に応答がなければ `timeout`。
  - ICMP の Port Unreachable は UDP の応答ではないので `ok` にしない。`status` は `refused`(TCP の RST を `refused` にするのと揃う)。`error` は `reason` が `icmp` のもの(6.1 節)。
    - Port Unreachable は、宛先でなく途中のファイアウォール(iptables の `REJECT` など)が返していることもある。`error` の `from` で、どちらが返したかが分かる。文書に書く。
  - ほかの ICMP の誤り(Host Unreachable、Time Exceeded など)は `status` が `unreachable`。`error` は同じく `reason` が `icmp` のもの。
  - `rtt_us` を付けるかは 6.1 節の規則による(ICMP がネットワークから届いたときだけ付ける)。
    - 宛先が自分のアドレス(127.0.0.1、`::1` など)なら、Port Unreachable の `from` も自分のアドレスになり、手元で作った誤りと同じに見えるので、`rtt_us` は付かない。宛先が 127.0.0.2 なら、送り元は 127.0.0.1 なので付く。自分を測ることはまずないので、規則はそのままにした。
- RTT の起点と終点
  - 起点は要求を送る直前、終点は最初の応答(または Port Unreachable)を受け取ったとき。サーバーの処理の時間を含む。
  - 時間は単調な時計(`System.monotonic_time/1`)で測る。行の `ts` は起点と同じ時点の壁時計(6.1 節の「要求を送った時刻」)。
  - NexPinger は起点を connect の前に取っている。UDP の connect は何も送らないので、違いはシステムコール1回分で、実質は同じ。Detchi では `ts` と意味を揃えるために、送る直前にした。
  - `timeout` は、送ってから応答を待つ時間。
- NTP の間隔
  - 公開の NTP サーバーは、短い間隔の問い合わせを制限する(Kiss-o'-Death を返す、捨てる)。NexPinger は NTP の `interval` の既定を 8 秒にし、それより短いと起動のときに警告している。
  - Detchi の `interval` の既定は 60 秒で、8 秒より十分長いので、NTP に特別な既定は設けない。
  - `service` が `ntp` で `interval` が 8 秒より短い測定には、**警告**を出す。
    - 出す場所は `detchi check-config` の出力と、起動のときの標準出力のログ。警告では止まらない(`check-config` の終了コードも 0)。
    - 宛先のアドレスによって警告を省くこと(プライベートアドレスなら自分で運用しているとみなす、など)はしない。`host` がホスト名なら、設定を読んだだけではアドレスが分からず、引き直しで変わることもある。また、プライベートアドレスでも自分で運用しているとは限らない(社内の NTP サーバー、プロバイダーの機器など)。警告は起動のときに1行出るだけなので、自分のサーバーなら読み流してもらえばよい。
    - 自分で運用していないサーバーに 8 秒より短い間隔で問い合わせないよう、文書にも書く。
- テストの注意:WSL2 の mirrored のネットワークでは、カーネルに選ばせて(ポート 0 で)bind した UDP のソケットを閉じた直後、そのポートへの最初の datagram に Port Unreachable が返らない。2回目からは返り(約 300ms の後)、番号を指定して bind したポートと TCP のソケットでは起きない(2026-10-27 に確かめた)。テストの閉じたポートは、番号を指定して bind して作る。TCP と違い、127.0.0.1 の閉じたポートでも Port Unreachable は返る。

### 4.2 TCP

NexPinger(`lib/nexpinger/prober.ex`)は `:gen_tcp.connect/4` でつなぎ、つながったら閉じるだけ。Detchi も、つなぐまでの時間を測ることは同じにして、ソケットは ICMP と同じく OTP の `socket` で扱う。誤りのキュー(4 節)と `socket:sockname/1` が使え、`socket:connect/3` にタイムアウトを渡せる。

- 送り方
  - 測るたびに新しいソケットを開き、宛先(`addr` と `port`)に connect し、閉じる。つながった後は何も送らず、何も読まない。
  - ソケットには `IP_RECVERR` / `IPV6_RECVERR` を付ける(4 節)。
  - 閉じるのは普通の close(FIN)。NexPinger と同じで、相手には普通につないで切っただけに見える。
    - 自分の側に TIME_WAIT が 60 秒残るが、測定1つにつき1つなので、数は問題にならない。
    - `SO_LINGER` を 0 にして RST で切れば TIME_WAIT は残らないが、機器によっては異常としてログに出るので採らなかった。
- 成功の条件
  - **SYN-ACK が返れば `ok`。** connect が返ったとき。
  - RST が返れば `refused`。`error` は `reason` が `errno` のもの(`econnrefused`)。RST はネットワークから届いたので `rtt_us` を付ける(6.1 節)。
  - ICMP の誤りが返れば、connect はすぐに失敗する。`error` は `reason` が `icmp` のもの(6.1 節)。
    - 試した例(2026-10-27):TTL を 1 にして 8.8.8.8 の 53 番へつなぐと、3ms で `ehostunreach`、誤りのキューに type 11 code 0、返してきたアドレスは最初のルーター。ARP が引けないアドレスへつなぐと、3.07 秒で `ehostunreach`、type 3 code 1、返してきたアドレスは自分。
    - Port Unreachable は `refused`。iptables の `REJECT` は TCP にも、既定では Port Unreachable を返す。`from` で、宛先でなくファイアウォールが返したと分かる。
    - カーネル 6.18 では、`IP_RECVERR` を付けなくても、TCP の誤りのキューに ICMP の誤りが入っていた。ほかのカーネル(Raspberry Pi のもの)でも同じかは確かめていないので、付けておく。
    - connect が失敗した後でも、`socket:sockname/1` は送り元のアドレスを返す(ARP の例で確かめた)。誤りを自分が作ったかの判定(6.1 節)は ICMP と同じにできる。
  - `timeout` の間に SYN-ACK も RST も ICMP の誤りもなければ `timeout`。
  - 途中の機器が、宛先の代わりに答えることがある。ファイアウォールの SYN プロキシやロードバランサーは SYN-ACK を返し、ファイアウォールは RST を返すことがある。RST は `errno` で書くので `from` がなく、どちらが返したかは分からない。文書に書く。
- RTT の起点と終点
  - 起点は connect の直前(SYN を送る直前)、終点は connect が返ったとき(SYN-ACK を受け取り、ACK を送ったとき)。行の `ts` は起点と同じ時点の壁時計。
  - **SYN の再送が RTT に入ることがある。** Linux は SYN-ACK が返らないと、1 秒後に SYN を送り直す(初めの RTO。`tcp_syn_retries` は 6)。受け付けの列が一杯のリスナーへ 5 秒のタイムアウトでつなぎ、1.5 秒後に列を空けると、2.05 秒後に `ok` になった(ループバックなので、本当の RTT はマイクロ秒の単位)。
    - `timeout` が既定の 1 秒ならまず起きないが、長くすると「1回の要求」(SNMP と UDP は再送しない。7.4 節)ではなくなる。
    - 止める方法はない。`TCP_SYNCNT` は OTP の `socket` が受け付けず(`{invalid, {socket_option, {tcp, syncnt}}}`。OTP 29 で確かめた)、受け付けても最小が 1 なので、1回は送り直す。
    - そのまま受け入れ、1 秒を超える RTT には SYN の再送が入っているかもしれないことを、利用者向けの文書に書く。
- 相手のログに残ることがある。sshd などは、つないで切るたびに `Connection closed by ... [preauth]` のような行を書く。60 秒ごとなら1日に 1440 行。fail2ban のような仕組みや、機器のログインの失敗の数え方に引っかかることもある。文書に書く。
- errno の振り分けは ICMP と同じ(4 節。`econnrefused` は `refused`、`ehostunreach`、`enetunreach`、`ehostdown`、`enetdown`、`eperm` は `unreachable`、ほかは `internal`)。手元のファイアウォールに `drop` で止められると、`eperm` は返らず `timeout` になる(4 節)。
- 権限は要らないので、ICMP のような起動のときの確認(4 節)はしない。
- テストの注意:WSL2 の mirrored のネットワークでは、127.0.0.1 の閉じたポートへの SYN が Windows に回り、RST が返らずにタイムアウトする(2026-10-27 に確かめた)。127.0.0.2 と `::1` では RST が返るので、テストではそちらを使う。`timeout` は、`backlog` を 0 にして accept しないリスナー(受け付けの列が一杯になると SYN を捨てる)で、手元で毎回同じに起こせる。

## 5. SNMP

- 値は**生の数値の OID**で記録する。MIB の名前は使わない(MIB ファイルの管理を抱えないため)。
- カウンターは生の値で残す。差分や bps への換算は、使う側に任せる。
- `sysUpTime.0` は Detchi が自動では足さない。サンプルの設定と文書で、任意の項目として勧める。
  - 役割は、機器の再起動(エージェントの再初期化)の検出と、正確な間隔の算出。
  - `sysUpTime.0` は、カウンターと**同じ要求**(1つの PDU の複数の varbind)に入れる。往復は1回で済む。GetBulk では `non-repeaters` に置ける。1つの要求に入りきらずに分けるときは、分けた要求ごとに入れる。
  - そのため、設定の単位は「1回の要求で取る OID の組」にしておくのが自然。
  - 注意:`sysUpTime` は TimeTicks(1/100 秒単位、32 ビット)なので、約 497 日で一周する。
- インデックスの付いた値(`ifHCInOctets.<ifIndex>` など)には、行を見分ける OID(`ifName`、`ifDescr`、`ifAlias` など)を同じ要求に入れることを、利用者向けの文書で勧める(2026-11-17 に `docs/configuration.md` に書いた)。`sysUpTime.0` と同じく、Detchi は自動では足さず、対応付けは使う側に任せる。インデックスの対応が変わることへの対処の全体は 10 節。
- 64 ビットのカウンター(`ifHC*`)を勧めることを文書に書く。32 ビットの `ifInOctets` は 1Gbps だと 30 秒あまりで一周する。
  - 参考:NMS 製品の扱いは大きく3通り。
    - 減ったらリセットとみなす(Prometheus の `rate()`、Zabbix)。
    - 一周とみなし、上限ではじく(RRDtool の COUNTER)。
    - sysUpTime で再起動を見る(Cacti)。
  - 標準の仕組みとして、RFC 2863 の `ifCounterDiscontinuityTime` もある。
- `snmpm` の使い方(2026-10-24 に、手元に立てた OTP の `snmpa` を相手に確かめた)
  - マネージャーは、設定のファイル(`manager.conf` など)と、書き込める `db_dir` を要る。`detchi run` の起動のときに、一時ディレクトリ(`System.tmp_dir!/0`。`TMPDIR` か `/tmp`)へ書き出してから `snmp` を起動する(9.1 節)。マネージャーのポートは 0(OS に選ばせる)にする。
    - 書き出す先は `<一時ディレクトリ>/detchi-<OS の pid>-<乱数>/`。起動のたびに新しく作り、止まるとき(`Application.stop/1`)に消す。同じホストで Detchi を2つ動かしてもぶつからない。書けなければ、理由を標準エラー出力に出して、終了コード 1 で止まる。
      - 共有の `/tmp` で、ほかのユーザーが同じ名前のディレクトリやシンボリックリンクを先に作っておくと、マネージャーのファイルを好きな場所へ書かせられる。そのため、名前に乱数(80 ビット)を入れて予測できなくし、既に何かあれば作らずに失敗させ(`mkdir`。`mkdir_p` ではない)、0700 にする。umask によっては `chmod` までグループが書けるので、`chmod` の後に空であることも確かめる。
      - 以前は `detchi-<OS の pid>` を消してから作り直していた。コンテナでは pid がいつも同じなので、SIGKILL などで残ったディレクトリも次の起動で片付いた。乱数の名前ではそれが片付かず、残る(数 KB ずつ)。`/tmp` を tmpfs にしていれば、コンテナを作り直すときに消える。
  - **マネージャーは IPv4 と IPv6 の両方で待ち受ける**(`manager.conf` の `transports`)。`address` で1つだけ書くと IPv4 だけになり、IPv6 の機器には送れない(`snmpm_net_if` が `Can not find transport` をログに出し、`timeout` になる)。機器を登録するときも、アドレスの族に合わせて `tdomain`(`transportDomainUdpIpv4` か `transportDomainUdpIpv6`)を渡す。渡さないと IPv6 のアドレスは `bad_address` で断られる(2026-10-27 に確かめた)。
    - IPv6 は、起動のときに UDP のソケットを `[::]:0` に bind できたときだけ待ち受ける。IPv6 のないホストでも `snmp` が起動できるように。待ち受けていない族の機器の行は `internal` にする(`snmpm` に送らせると、ログを出して `timeout` になり、機器が応答しないのと区別できないため)。
  - **マネージャーは、登録した機器のアドレスとポートから届いたものだけを受け取る**(受信のフィルター。2026-12-25 に決めて実装した。`Detchi.Snmp.Filter`)。
    - 背景:マネージャーのソケットは、すべてのアドレス(`0.0.0.0:<ポート>` と `[::]:<ポート>`)で待ち受け、機器ごとに connect しないので、どこから届いたものも受け取る。2026-12-25 に、Detchi と同じ設定の `snmpm`(OTP 29、snmp 5.20.4)へ、手元でパケットを投げて確かめた(`detchi run` の escript でも同じログが出た)。
      - 登録していない送り元からのものは、Detchi の user ではなく、`snmpm` の既定の user(`snmpm_user_default`)に渡り、1通ごとに十数行の notice のログが出る。解読できないものはバイト列が、trap などは varbind がログに出る。get-request は、`snmpm_server` が error のログ(`received crap`)を出す。ポートに届けば、誰でも標準出力のログを膨らませられる。
      - inform には、誰からでも応答(get-response)を返す(`inform_request_behaviour` の既定の `auto`)。送り元を偽れば、反射に使える(大きさはほぼ同じで、増幅はない)。
      - **v2c の応答は、要求の ID だけで照合する。** 別のアドレスからでも、同じアドレスの別のポートからでも、community が違っても、`sync_get2` は `ok` を返した。要求の ID は1ずつ増える。偽の値は、行の `addr` が `snmpm:agent_info/2` から書かれる(上)ので、記録からは見分けられない。
      - 既定の user がログに出すこと、`bind_to` の既定でどのアドレスでも待ち受けることは、OTP の文書にある。要求の ID だけで照合することは、文書にない。
    - 方式:`snmpm` の網のフィルター(`snmpm_network_interface_filter`)を実装し、マネージャーの環境の `net_if: [options: [filter: [module: ...]]]` で渡す(`Detchi.Snmp.configure/1`)。`accept_recv(Domain, {Addr, Port})` は、受け取った直後、解読する前に呼ばれ、`false` を返すと、`snmpm` は捨てて `netIfMsgInDrops` を1つ増やすだけになる。ログも応答もない。ほかの3つ(`accept_send/2`、`accept_recv_pdu/3`、`accept_send_pdu/3`)はいつも `true` を返す。
      - `snmpm_net_if` は、マネージャーが転送の領域(`transports`)を使わない古い設定のときだけ、古い形の引数(`(IP, Port)`)で呼ぶ。Detchi は IPv4 だけで待ち受けるときも領域を書くので、いつも `(Domain, {Addr, Port})` になる(ソースで確かめた)。IPv6 では `Addr` が8つ組のアドレスになることを、テストで確かめた。
      - 2026-12-25 に手元で確かめた:r1 のアドレスとポートだけを通すと、ほかの送り元からのもの(解読できないもの、trap、inform、get-request、知らない ID の応答)はすべて、ログも応答もなく消えた。別のアドレスからと、同じアドレスの別のポートからの偽の応答は `timeout` になった。r1 からの応答は、これまでどおり `ok` になった。
      - OTP の文書は、このフィルターの用途を「テストや負荷の調整」としか書いていない。送り元を絞るのに使うのは Detchi の判断。
    - 通す送り元の表:ETS に `{{Domain, {Addr, Port}}, 機器の名前}` を入れる(`bag`)。`accept_recv` は、キーがあるかだけを引く。フィルターは `snmpm_net_if` のプロセスの中で、届いたもの1通ごとに呼ばれるので、軽くする。
      - 書くのは、`snmpm` に機器を登録する処理(Resolver から呼ばれる。3.1 節)。その機器の新しい行を足してから、古い行を消す。アドレスが変わらないとき(Resolver が起動し直したとき)に、通さない間ができないように。同じアドレスとポートに2つの機器を登録してもよい(下)ので、キーは機器の名前と組にして、片方を消してももう片方が残るようにする。
      - 表は、アドレスの表(3.1 節)と同じく、`Application.start/2` を動かすプロセスが持つ。Resolver が起動し直しても消えない。
      - **アドレスが変わったときは、前のアドレスへ送った要求の応答を捨てる。** その回は `timeout` の行になる(行の `addr` は前のアドレスなので、食い違わない)。前のアドレスの行を、待つ時間の分だけ残す案もあるが、起きるのはアドレスが変わったときの1回だけなので、そこまではしない。
    - **フィルターの例外は、閉じる側に倒す。** `snmpm_net_if` は、`accept_recv` の例外を捕まえて、`false` のときだけ捨てる(例外のときは通す。ソースで確かめた。文書にはない)。そのため、フィルターの中で例外を捕まえて `false` を返す。表がまだない間(`snmp` は Detchi のアプリケーションより先に起動する。3.1 節)も、届いたものは捨てる。機器はまだ登録されていないので、失うものはない。
    - 採らなかった案
      - 既定の user を、何も出さないモジュールに替える(`def_user_mod`)。既定の user から出るログは消えるが、`snmpm_server` の `received crap` のログと、inform への応答は残った(確かめた)。フィルターがあれば、知らない送り元のものは既定の user まで届かない。
      - inform に応答しない(`inform_request_behaviour: user` にして、`handle_inform/3` が `no_reply` を返す)。応答しなくなることは確かめた。フィルターの後に届く inform は、登録した機器のアドレスとポートからのものだけなので、要らない。
      - 待ち受けるアドレスを設定で選ばせる(`bind_to`)。受け取るインターフェースは狭まるが、送り元は絞れない。設定の項目も増える。
    - 残ること:登録した機器のアドレスとポートを両方偽り、要求の ID を当てた v2c の偽の応答は、通る。v2c には認証がないので、どのマネージャーでも防げない。v3 の認証付き(authNoPriv、authPriv)では、`snmpm` が応答の認証を確かめるはず(偽の応答では確かめていない)。利用者向けの文書(`docs/configuration.md` の「Credentials and safety」)に書いた。
    - テストで確かめたこと:ほかの送り元からのもの(解読できないもの、trap、inform、get-request、応答)が、ログも応答もなく捨てられること(`netIfMsgInDrops` で数える)。別のアドレスからと、同じアドレスの別のポートからの偽の応答が `timeout` になること。登録した機器の応答が `ok` になること。アドレスが変わったときに、新しいアドレスを通し、前のアドレスを通さないこと。同じアドレスとポートの2つの機器の片方を登録し直しても、もう片方は通ること。IPv6 でも同じこと。表がなければ何も通さないこと。フィルターがいつも通すように書き換えると、表のない場合と2つの機器の場合のほかは落ちる(確かめた)。
    - escript の `detchi run` でも、`snmp` が起動し、知らない送り元からのものがログを出さずに捨てられることを確かめた(2026-12-25)。
  - **SNMP の行の `addr` と `port` は、`sync_get2` の直前に `snmpm:agent_info/2`(`address` と `port`)で読む。** 表のアドレス(3.1 節)は、測るかどうかの判断にだけ使う。Resolver は `snmpm` に登録してから表に入れるので、その間に測ると、表の古いアドレスを書いて新しいアドレスへ送ることになるため。
    - 0.2.4 までは `taddress` で一度に読んでいた。`snmpm` はこれを受け付けるが、型(`agent_config_item()`)に `taddress` がない(OTP 27 と 29 で確かめた)。そのため Dialyzer が `measure/3` を「戻らない」と見なし、v3 の処理の大半を解析しなかった(8 節)。`address` と `port` は、どちらも `snmpm` が `taddress` から取り出して返す。2回に分けた読み取りの間に登録し直されると、古いアドレスと新しいポートが組み合わさりうるが、ポートは登録し直しの理由(アドレスの変化)では変わらない。
  - `sync_get2` の結果の振り分け
    - `noError` は `ok`。varbinds を書く。
    - `errorStatus` が 0 でなければ `error`(`reason` は `snmp`)。`rtt_us` は付け、varbinds は書かない(6.1 節)。
    - `{timeout, _}` は `timeout`。
    - ほかの誤り(`not_found`、`send_failed`、`snmpm` のプロセスがない、など)と、待ち受けていない族は `internal`。理由はログにだけ出し、`snmpm` の項は種類の名前(`not_found`、`send_failed, tooBig` など)だけを書く。項には機器の設定(community)が入りうるので、`inspect` しない。
    - SNMP の行には、`snmpm` の結果がなくても(`timeout`、`internal`)、`port` と `snmp` の `version` と `op` を書く。UDP の行にいつも `udp.service` を書くのと同じ。
  - community がログに出ないことは、テストで確かめる(機器の登録、登録し直し、成功、`internal` の経路で、Logger の出力を拾って探す)。
  - 手元のエージェントを相手に `detchi run` を動かし、IPv4 と IPv6(`::1`)の両方で記録されることを確かめた(2026-10-27)。IPv6 の最初の要求だけ RTT が 13.9ms で、あとは 0.7ms 台だった。
  - マネージャーの最大の大きさ(`max_message_size`)は 65535 にする。要求がこれを超えると、マネージャーは送る前に断る(`send_failed`)。応答の大きさの判断は、エージェントに任せる(超えれば `tooBig` が返る)。
  - 機器は `snmpm:register_agent/3` で登録し、`snmpm:sync_get2/4` で取る。応答は `{varbind, OID, 型, 値, 番号}` の並びで、型は `'OCTET STRING'`、`'OBJECT IDENTIFIER'`、`'INTEGER'` などの atom、例外は型が `'NULL'` で値が `noSuchObject` などの形。記録の型の名前(6.1 節)への対応表を実装に持つ。OctetString の値は charlist で返る。
  - タイムアウトの後に届いた応答は、user のモジュールの `handle_pdu/4` に渡る。捨てる。
  - `sync_get2` の返り値(2026-10-27 に、同じ VM に立てた `snmpa` を相手に確かめた)
    - 応答:`{ok, {ErrorStatus, ErrorIndex, Varbinds}, Remaining}`。誤りがなければ `{noError, 0, [...]}`、`tooBig` なら `{tooBig, 0, []}`。
    - 応答がない:`{error, {timeout, ReqId}}`。500ms を指定して 500.3ms で返った。
    - 登録していない機器:`{error, not_found}`。
    - 要求が `max_message_size` を超える:`{error, {send_failed, ReqId, tooBig}}`。
    - `snmpm` は再送しない。community を誤った要求を 3 秒待つ間に、エージェントの `snmpInBadCommunityNames` は 1 だけ増えた。7.4 節の「再送 0 回」は、何も設定しなくてもそうなる。
  - **機器が受け付けられる大きさを超える要求は、`tooBig` ではなく `timeout` になる。** エージェントの最大の大きさを 484 にして、約 39KB の要求(OID 3000 個)を送ると、エージェントは黙って捨てた。`tooBig` は応答が大きすぎるときにだけ返る。OID を多く入れすぎた測定が `timeout` になりうることを、利用者向けの文書に書く。
  - 同じアドレスとポートに2つの機器を登録すると、アドレスから機器の名前を引く表(3.1 節)は、後に登録したほうで上書きされる。片方を消すと、もう片方の分も消える(確かめた)。v2c では困らないので、設定の検査では禁じない。
    - v3 でも禁じない(2026-11-17)。`handle_report/3` に渡る機器の名前はこの表から引くので、`handle_report/3` に来る report(下の v3 の時刻の同期)は、後に登録したほうの機器の Attempt に届く。先に登録したほうでは、時刻の同期の送り直しができず、その回が `timeout` になりうる。ただし、`snmpm` は report を受けたときに engine ID ごとの時刻の写しを直すので、次の回は通る。損は、起動したときと機器が再起動したときに1行ずつで、禁じるほどではない。
  - **SNMP の行の `status` は `ok`、`timeout`、`error` だけになる。** `snmpm` のソケットは機器ごとに connect していないので、ICMP の誤り(Port Unreachable など)が見えない。エージェントがいない、ポートが閉じている、community が誤っている、のどれも `timeout` になる。利用者向けの文書に書く。
  - **RTT には `snmpm` の処理の時間が含まれる。** `sync_get2` の前後で測るので、マネージャーの内部のプロセスを渡る時間が入る。ループバックで 0.3〜1.1ms(ICMP は 0.15ms)。利用者向けの文書に書く。
    - `snmpm` は自分のプロセスの中で要求を組み立てて送るので、本当に送った時刻は Detchi から取れない。`ts` と RTT の起点は `sync_get2` を呼ぶ直前にする(3.1 節)。要求の組み立て(v3 では認証と暗号の計算も)が RTT に入る。v3 の分は下の v3 の項。
- 版は v2c と v3 の両方に対応する。v3 は 2026-11-17 に実装した。以下は、手元の `snmpa`(OTP 29、snmp 5.20.4)を相手に確かめたこと。
  - 方式:認証は MD5、SHA-1、SHA-224、SHA-256、SHA-384、SHA-512。暗号は DES(CBC)と AES-128(CFB)。noAuthNoPriv、authNoPriv、authPriv のどれも受け付ける(7.2 節)。`snmpm` が持つものすべて。AES-192 と AES-256 は `snmpm` が持たない。
    - MD5 と DES も受け付ける(2026-11-17 に決めた)。弱いことを理由に断るなら、平文の community の v2c も断るべきことになるため。弱さは利用者向けの文書に書く。
    - DES は、OpenSSL 3 では legacy の扱いで、`crypto` が使えないことがある。使えなければ `snmpm` が USM のユーザーの登録を断り、その行は `internal` になる。
  - 鍵:`snmpm` の USM は、パスフレーズではなく、機器の engine ID で局所化した鍵を受け取る。パスフレーズを書いてもらい、engine ID を調べてから `snmp:passwd2localized_key/3` で鍵にする。
    - 暗号の鍵は、`priv_pass` を `auth` のハッシュで局所化した鍵の先頭 16 バイト。DES では鍵と pre-IV(RFC 3414 の 8.1.1.1 節)、AES-128 では鍵(RFC 3826 の 1.2 節)。Cisco も net-snmp も同じ。
    - 鍵の計算は、SHA-256 で約 13ms。engine ID を調べたときに1回だけ行う。
    - noAuthNoPriv でも、USM のユーザーの登録は要る(ないと `snmpm` は送らずに `send_failed, unknownSecurityName` を返す)。
    - **`snmpm` は、USM のユーザーを (engine ID, ユーザー名) の組で1つしか持てない。** 同じエージェントに同じユーザー名で届く機器は、同じ登録を使う。
      - 2026-11-17 に実機で起きた:sw と、sw と同じアドレスで `auth_pass` だけを誤った機器を並べた。後から engine ID を調べた誤ったほうの鍵で登録が上書きされ、正しいほうの sw も、その後ずっと `usmStatsWrongDigests` になった。
      - そこで、engine ID を調べたときに同じ組の登録がもうあれば、方式と鍵を比べる(`snmpm:usm_user_info/3`)。同じならそのまま使う。違えば上書きせず、後から来た機器の Attempt を例外で終える(行は `internal`)。ログには、両方の機器の名前を出す(資格情報は出さない)。誰が登録したかは、待っている Attempt の ETS の表に `{{:usm, engine_id, user}, 機器}` で入れておく。
      - 先に調べたほうが勝つので、どちらが正しいかは Detchi には分からない。それでも、正しいほうが黙って壊れ続けるよりよい(2026-11-17 に決めた)。設定の検査では engine ID が分からないので、起動の前には見つけられない。
      - 前の登録は外さない。同じ機器が engine ID を調べ直したとき(アドレスが変わったときなど)は、鍵が同じなので、そのまま使う。
  - **engine ID の発見(RFC 3414 の 4 節)は Detchi が行う。** `snmpm` は実装していない(`snmpm:discovery` はコメントアウトされている)。
    - 中身:engine ID、ユーザー名、varbind が空の、noAuthNoPriv の get(reportable)を UDP で送る。返った report(`usmStatsUnknownEngineIDs`)の `msgAuthoritativeEngineID` を取る(`Detchi.Snmp.Discovery`。符号化と解読は `snmp_pdus`)。資格情報は入らない。
    - いつ:Resolver は、v3 の機器を engine ID を空にして `snmpm` に登録する。Attempt が、engine ID が空なら調べ、USM のユーザーを登録してから、`snmpm:update_agent_info/4` で engine ID を入れる。登録し直し(アドレスが変わったとき、Resolver が起動し直したとき)と、`usmStatsUnknownEngineIDs` の report で空に戻し、次の Attempt が調べ直す。
    - Resolver ではなく Attempt で調べる理由:Resolver で調べると、起動したときに機器が応答しなければ、Resolver が止まるか、調べ直す仕組みを別に持つことになる。Attempt なら、応答がなければその回が `timeout` の行になり、次の回にまた調べる。調べる時間も、測定の `timeout` の中に収める。`ts` は調べ始めた時刻。
    - 1つの機器を同時に調べるのは、1つの Attempt だけ(`:global.set_lock/3` をこのノードの中だけで使う。持ち主が死ねば外れる)。ほかの Attempt は、自分の締め切りまで待つ。
    - engine ID が空のまま `sync_get2` を呼ぶと、`snmpm` は送らずに `send_failed, unknownSecurityName` を返し、メッセージをログに出す。そうならないように、送る前に調べる。
  - **時刻の同期(RFC 3414 の 2.3 節)も Detchi が行う。**
    - 仕組み:v3 の認証付きのメッセージには、エージェントの engineBoots(起動の回数)と engineTime(起動してからの秒数)を書く。古いメッセージを送り直す攻撃を防ぐため。エージェントは、自分の値と食い違えば(engineBoots が違う、engineTime が 150 秒を超えてずれる)処理しない。代わりに `usmStatsNotInTimeWindows` の report を、自分の値を入れて、認証を付けて返す。マネージャーはそれで、engine ID ごとに持つエージェントの時刻の写しを直し、要求を送り直す。
    - そのため、起動して最初の要求(写しがないので 0 を書く)と、エージェントが再起動した後の最初の要求(engineBoots が増える)は、必ず report で断られる。
    - `snmpm` は写しを直すが、送り直さない。しかも、この report が要求のセキュリティの条件に合うと、待っている `sync_get2` ではなく、user の `handle_report/3` に渡す(`snmpm_server:handle_snmp_report/4`)。何もしなければ、timeout まで待って `timeout` の行になる(1000ms の timeout をそのまま待った)。条件に合わない report(パスフレーズの誤りのように、認証が通らないものなど)は、`{error, {invalid_sec_info, _, {_, _, Varbinds}}}` として `sync_get2` に返る。`usmStatsNotInTimeWindows` が、こちらで返ることもあった(テストで、両方の経路が起きた)。
    - そこで、`Detchi.Snmp.User` の `handle_report/3` が、report を、その機器を待っている Attempt に送る(待っている Attempt は、`Detchi.Snmp.register_user/0` が作る ETS の表に入る)。Attempt は、`sync_get2` をタスクで動かし、タスクの結果と report の両方を待つ。`usmStatsNotInTimeWindows` が来たら(どちらの経路でも)、同じ Attempt の中で1回だけ送り直す。ほかの report は `snmp_report` の行にする(6.1 節)。
    - **この送り直しは、時刻を合わせるプロトコルの手順で、失われた要求の再送ではない。** 「再送 0 回」(7.4 節)とはぶつからないと判断した(2026-11-17)。送り直さなければ、起動したときと機器が再起動したときに、機器は応答しているのに `timeout` の行が残り、記録として正しくない。行の `ts` と RTT は、送り直した要求のもの。送り直しも、測定の `timeout` の中に収める。
    - `snmpm` は、user の関数を自分の別のプロセス(cbproxy)で呼ぶので、report が Attempt に届く時刻は少し遅れる。送り直した後に、1回目の要求への report が届くことがある。そのため、送り直した後に `handle_report/3` から来た `usmStatsNotInTimeWindows` は、1回目の分とみなして無視する。`handle_report/3` から来た report の RTT には、この遅れが入る。
    - `handle_report/3` が受け取るのは機器の名前だけで、要求の ID はない。同じ機器に同時に2つの Attempt があると、片方への report が両方に届く。測る時刻は名前から散らしてある(7.5 節)ので、まず起きない。起きても、`usmStatsNotInTimeWindows` なら余分に1回送るだけで済む。
    - `snmpm` の内部の `snmpm_config:set_usm_eboots/2` などで写しを直接書く案は、文書にない API なので採らなかった。テストで、機器の再起動を真似るのにだけ使う。
  - RTT:ループバックで、authPriv の get が 0.4〜0.6ms(v2c は 0.3〜1.1ms)。認証と暗号の計算の分は目立たない。
  - 確かめた report の OID:`usmStatsUnknownEngineIDs`(engine ID の誤り)、`usmStatsUnknownUserNames`(ユーザー名の誤り)、`usmStatsWrongDigests`(認証の鍵の誤り)、`usmStatsDecryptionErrors`(暗号の鍵の誤り)、`usmStatsNotInTimeWindows`。どれも `varbinds` の先頭の OID を `snmp_report` の `oid` に書く。
    - **`priv_pass` だけの誤りは、エージェントによって `snmp_report` か `timeout` になる**(2027-01-02 に確かめた)。report が来なければ、Detchi にはほかの `timeout` と区別できない。
      - OTP の `snmpa`(SHA-1 と AES-128):ほぼ毎回、`usmStatsDecryptionErrors` の report を返す。復号の直後に、先頭が SEQUENCE の形かだけを調べるため。壊れた中身がたまたまその形に見えると、net-snmp と同じく捨てて `timeout` になる(4000 回のうち 6 回)。テストは、`timeout` なら測り直す。
      - net-snmp 5.9.5.2(SHA-256 と AES-128。Koitohan のスモークテスト):report を返さずに捨て、毎回 `timeout` になる。`snmpd` のデバッグログには `security service 3 error parsing ScopedPDU` が出る。`usmStatsDecryptionErrors` は 0 のままで、`snmpInASNParseErrs` が要求のたびに 1 ずつ増える。
      - 理由:認証は `auth_pass` の鍵で通る。AES-CFB には詰め物も完全性の確認もないので、誤った鍵でも復号そのものは失敗せず、壊れた ScopedPDU になる。その解析の失敗を、復号の誤りとして report で返すか、壊れたメッセージとして捨てるかが、エージェントで違う。
      - Cisco IOS XE 17.18.2(IOL。SHA-512 と AES-128):ルーター2台で、14 回ずつすべて `timeout` になった。同時に正しい `priv_pass` で測ったほうは、29 回のうち 28 回が `ok`。機器のログとカウンタは見ていない。
      - DES と、ほかのエージェントでは確かめていない。

## 6. 記録

### 6.1 形式

- 形式は **JSON Lines**。
- 1回の測定を1行で、そのまま書く(集約しない。RRD のように丸める形式は「統計処理」にあたるので使わない)。
- **失敗も1行として残す**(タイムアウトなど)。残さないと、ロスとデータの欠落が区別できない。
- 時刻は **RFC 3339(タイムゾーンのオフセット付き)**。
  - 行に付ける時刻は、**Detchi の時計で、観測を始めた時刻**にする。
    - ポーリング(ICMP、TCP、UDP、SNMP)では、要求を送った時刻(RTT と SNMP で同じ意味にするため)。
    - 将来のプッシュ型(NETCONF の通知、gNMI の Subscribe)では、受け取った時刻。機器の付けた時刻(`eventTime`、`timestamp`)は、プロトコルの入れ子に生のまま入れる。機器の時計はずれることがあり、NETCONF の replay や gNMI のつなぎ直しでは古い時刻のものがまとめて届くため。暫定の決めで、実機で確かめてから考え直す。
  - マイクロ秒まで書く(同じ機器への測定が同じ秒に重なっても、順序が分かるように)。秒の小数はいつも 6 桁。
  - オフセットはいつも数字で書く。`TZ=UTC` でも `Z` ではなく `+00:00`。書き方が混ざらず、文字列のまま並べるときにも都合がよい。

#### スキーマ

行は、測定の行と、Detchi 自身の出来事の行の2種類。測定の行には `protocol` があり、出来事の行には `event` がある。どちらがあるかで見分ける。

例(SNMP の行は読みやすいように改行してあるが、実際は1行):

```json
{"v":1,"ts":"2026-10-23T21:00:00.123456+09:00","target":"core1","probe":"ping","protocol":"icmp","addr":"192.0.2.1","status":"ok","rtt_us":1234}
{"v":1,"ts":"2026-10-23T21:01:00.120001+09:00","target":"core1","probe":"ping","protocol":"icmp","addr":"192.0.2.1","status":"timeout","timeout_ms":1000}
{"v":1,"ts":"2026-10-23T21:00:00.130000+09:00","target":"core1","probe":"dns","protocol":"udp","addr":"192.0.2.1","port":53,"status":"ok","rtt_us":2345,"udp":{"service":"dns"}}
{"v":1,"ts":"2026-10-23T21:00:00.135000+09:00","target":"core1","probe":"ssh","protocol":"tcp","addr":"192.0.2.1","port":22,"status":"refused","rtt_us":456,"error":{"reason":"errno","errno":"econnrefused"}}
{"v":1,"ts":"2026-10-23T21:00:00.140000+09:00","target":"core1","probe":"if-uplink","protocol":"snmp","addr":"192.0.2.1","port":161,"status":"ok","rtt_us":5678,
 "snmp":{"version":"v2c","op":"get","varbinds":[
   {"oid":"1.3.6.1.2.1.1.3.0","type":"TimeTicks","value":123456},
   {"oid":"1.3.6.1.2.1.31.1.1.1.1.1","type":"OctetString","value":"Gi0/1"},
   {"oid":"1.3.6.1.2.1.31.1.1.1.6.1","type":"Counter64","value":18446744073709551615}]}}
{"v":1,"ts":"2026-10-23T21:00:00.000000+09:00","target":"core1","event":"start"}
```

共通の項目:

| 項目 | 内容 |
| --- | --- |
| `v` | スキーマの版(整数)。 |
| `ts` | 測定の行では観測を始めた時刻(上を参照)。出来事の行では出来事の時刻。 |
| `target` | 機器の名前(設定で付ける名前。形は 6.2 節)。 |

測定の行の項目:

| 項目 | 内容 |
| --- | --- |
| `probe` | 設定に付けた測定の名前。 |
| `protocol` | `icmp`、`tcp`、`udp`、`snmp`。将来は `gnmi`、`netconf` も入る。 |
| `addr` | 実際に送った宛先の IP アドレス(名前ではない。DNS の答えが変わっても、何を測ったかが分かるように)。IPv6 は RFC 5952 の正規形(英小文字で、ゼロを省略する形)。末尾を点で区切って書くのは IPv4 射影(`::ffff:192.0.2.1`)だけで、廃止された IPv4 互換(`::/96`)は16進で書く(`::c000:201`。`:inet.ntoa` は `::192.0.2.1` と書くので使わない)。 |
| `port` | TCP、UDP、SNMP の宛先のポート。SNMP では機器の `snmp.port`(7.2 節)。161 でないポートを使う機器でも、何を測ったかが行から分かるように。 |
| `status` | `ok`、`timeout`、`unreachable`、`refused`、`error` のどれか。 |
| `rtt_us` | 要求を送ってから応答を受けるまでの時間。マイクロ秒の整数。SNMP の行にも付ける。ネットワークから何か返ってきたと分かるときだけ付ける(`ok`、TCP の RST、ネットワークから届いた ICMP の誤り、SNMP の `errorStatus`)。ICMP の誤りが手元で作られたとき(`error` の `from` が自分のアドレス。ARP が引けなかったときなど)と、`reason` が `errno` の `unreachable` には付けない(その時間は RTT ではないため)。 |
| `timeout_ms` | `status` が `timeout` のときの、待った時間。 |
| `error` | `status` が `ok` でも `timeout` でもないときの理由(形は下を参照)。 |

- プロトコルに固有の項目は、プロトコルの名前の下に入れ子にする(例の `"snmp":{...}`)。将来 gNMI や NETCONF の項目が増えても、共通の項目とぶつからない。ただし `port` のように RTT で共通に使うものは、入れ子にしない。
- UDP の行には、送った要求の種類(設定の `service`)を `"udp":{"service":"dns"}` と書く。ポートの既定を変えたとき(5353 で `dns` を送る、など)にも、何を送ったかが行から分かるように。設定のフィンガープリント(7.9 節)にも含まれるが、フィンガープリントは人が読めない。
- SNMP の値(`varbinds`)
  - OID をキーにしたオブジェクトではなく、配列にする。要求した順序が残り、GetBulk や walk で同じ形を使える。
  - `type` には SNMP の型(`Integer`、`OctetString`、`ObjectIdentifier`、`IpAddress`、`Counter32`、`Gauge32`、`TimeTicks`、`Opaque`、`Counter64`)を書く。`noSuchObject`、`noSuchInstance`、`endOfMibView` の例外もここに書き、`value` は書かない。例外があっても、要求全体の `status` は `ok` のまま。
    - `snmpm` は Gauge32 を `'Unsigned32'` として返す(BER のタグが同じで、MIB なしでは区別できない)。記録では `Gauge32` と書く。
    - 値そのものが NULL の varbind(`snmpm` では `{'NULL', 'NULL'}`。例外とは別)は、`type` を `Null` とし、`value` は書かない。
  - 型ごとの `value` の形
    - `Integer`、`Counter32`、`Gauge32`、`TimeTicks`、`Counter64`:数値(`Integer` は負の数もある)。
    - `ObjectIdentifier`:点で区切った文字列(`"1.3.6.1.2.1.2.2.1.1"`)。
    - `IpAddress`:点で区切った文字列(`"192.0.2.1"`)。4 バイトでないもの(壊れた応答)は `hex` に書く。
    - `Opaque`:いつも `hex` に書く。
  - OctetString は、正しい UTF-8 で、制御文字が `\t`、`\n`、`\r` だけのものは `value` に文字列で書く。そうでないもの(MAC アドレス、NUL や DEL などほかの制御文字を含むもの)は `hex` に書く。どちらで書いたかは項目の名前で分かる。
    - 制御文字は Unicode の Cc(C0 の U+0000〜U+001F、DEL の U+007F、C1 の U+0080〜U+009F)。C1 も JSON では逃がされずにそのまま書かれ、見えないので、`hex` にする。
    - 改行を含む `sysDescr`(Cisco などでよくある)が文字列で読めるように、`\t`、`\n`、`\r` は許す。JSON では `\n` などに逃がされるので、1行に収まる。
    - 末尾に NUL を付ける機器もあるが、それも `hex` にする。元の値を正確に残すため。
  - `hex` は英小文字の16進で、区切りを入れない(`"001122aabbcc"`)。
  - **Counter64 も数値で書く**(文字列にしない)。
    - jq 1.7 以上は数値を書かれたとおりに保つので、そのまま出力する(`select` で絞る、など)ときと、比べるときは正確。文字列にしても、jq で計算するには `tonumber` が要り、精度は同じように落ちるので、利点がない。
    - 計算すると double(IEEE 754)になり、2^53 を超えた部分の精度は落ちる。jq 1.7 で確かめた例:`18446744073709551615 - 1` は `18446744073709552000`、`9007199254740993 - 9007199254740992` は `0`。
    - バイトのカウンターが 2^53 に届くのは、100Gbps で流し続けて約 8 日、10Gbps で約 83 日、1Gbps で約 2.3 年。ただし差分の誤差は、2^64 の近くでも1回あたり最大 2048 なので、レートの計算にはまず効かない。等しいかの判定や一周の判定のように正確さが要るときは、Python などの任意精度の言語で扱う。これを利用者向けの文書に書く。
- 資格情報に当たるもの(community、v3 のユーザーや鍵)は行に入れない。資格情報のプロファイルの名前も入れない(要らないので)。
- 名前を一度も引けていない機器(7.6 節)の行には、`addr` を書かない。`status` は `error`、`error` の `reason` は `resolve`。

版(`v`)とキーの順序:

- 項目を足すだけなら `v` を上げない。読む側は知らない項目を無視するものとする。項目の意味を変える、項目を消す、型を変えるときだけ上げる。5 年分を読む道具が、版ごとの違いを扱えるように。利用者向けの文書に書く。
- キーの順序は固定する。共通の項目(`v`、`ts`、`target`)を先に、次に `probe` か `event`、`protocol`、と例のとおりに並べ、プロトコルの入れ子は最後に置く。`zgrep` で人が読むときに楽なので。
  - JSON は OTP 標準の `json` モジュールで書く(OTP 28 以上を要求しているので使える。依存を増やさない)。`json:encode/1` にマップを渡すとキーの順序は不定になる(OTP 29 で `{"addr":"x","v":1,"ts":"t","target":"a"}` になった)。`json:encode_key_value_list/2` を使えば、並べた順で出ることを確かめた。

`error` の形:

- `reason`(Detchi が決めた語のどれか)と、語ごとの項目を持つオブジェクト。

  ```json
  "error":{"reason":"errno","errno":"ehostunreach"}
  "error":{"reason":"icmp","type":11,"code":0,"from":"192.0.2.254"}
  "error":{"reason":"snmp","error_status":"genErr","error_index":2}
  "error":{"reason":"snmp_report","oid":"1.3.6.1.6.3.15.1.1.5.0"}
  "error":{"reason":"resolve","errno":"nxdomain"}
  "error":{"reason":"internal"}
  ```

  | `reason` | 場面 | 項目 | `status` |
  | --- | --- | --- | --- |
  | `errno` | OS のソケットの誤りで、ICMP の詳しいことがないもの(TCP の RST、手元に経路がない、手元のファイアウォールが捨てた、など) | `errno` | `refused`、`unreachable` |
  | `icmp` | ICMP、TCP、UDP の測定に ICMP の誤りが返った(誤りのキューから読めたとき。4 節) | `type`、`code`、`from` | `refused`(Port Unreachable)、`unreachable`(それ以外) |
  | `snmp` | 応答の `errorStatus` が 0 でない | `error_status`、`error_index` | `error` |
  | `snmp_report` | v3 の report PDU が返った(`usmStatsWrongDigests` など) | `oid` | `error` |
  | `resolve` | 名前を一度も引けていない(7.6 節) | `errno` | `error` |
  | `internal` | 想定していない失敗 | なし | `error` |

- **自由な文の項目は持たない。** 決まった語と数値だけを書く。ライブラリの誤りの文面や項には何が入るか分からず(7.1 節の `yamerl` の例)、資格情報が漏れうるため。`internal` の詳しいことは、資格情報を除いて標準出力のログにだけ書く。
  - NexPinger は、よく出る理由を英語の文(`connection refused` など)に直し、それ以外は `inspect(reason)` をそのまま書いている。NexPinger には資格情報がないのでそれで困らないが、Detchi では同じことができない。また、5 年分を機械的に絞るには、文より決まった語のほうが扱いやすい。
- `errno` は、Erlang が返す errno の名前をそのまま書く(`econnrefused`、`ehostunreach`、`enetunreach` など。NexPinger のように文には直さない。対象は Linux だけなので、OS による違いを吸収しなくてよい)。名前解決の誤り(`nxdomain` など)も、`:inet.getaddr` が返す名前をそのまま書く。
- `icmp` の項目
  - `type` と `code` は ICMP の type と code の数値。ICMPv4 と ICMPv6 で番号の体系が違う(Time Exceeded は v4 で 11、v6 で 3)ので、`addr` の形でどちらかを読み分ける。名前に直さないのは、数値なら知らない値も失わずに残せるため(5 節の OID と同じ考え)。
  - `from` は ICMP の誤りを返してきたアドレス(`addr` と同じく、IPv6 は RFC 5952 の正規形)。宛先、途中のルーター、ファイアウォール、自分(ARP が引けなかったときなど)のどれもありうる。
  - 自分のアドレスかどうかは、connect したソケットの送り元のアドレス(`socket:sockname/1`)と比べて決める(`rtt_us` を付けるかの判断。上の表)。
  - `status` は、Port Unreachable(v4 は type 3 code 3、v6 は type 1 code 4)なら `refused`、それ以外は `unreachable`。
  - ICMP の誤りでも誤りのキューが空なら(想定していないが)、`reason` は `errno` で書く。
- ARP が引けないときの Host Unreachable は約 3 秒後に来るので、`timeout` が既定の 1 秒なら、先に `timeout` になる。
- `snmp` の `error_status` は RFC 3416 の名前(`tooBig`、`genErr` など。varbinds の `type` と同じく RFC の綴り)。`error_index` は1から始まり、設定の `oids` の順を指す。0 は特定の varbind を指さない(`tooBig` は RFC 3416 のとおり 0 で返り、varbinds は空。2026-10-24 に確かめた)。この行には `varbinds` を書かない(誤りのときの値は意味を持たない)。
- `snmp_report` の `oid` は、report PDU に入っていた `usmStats*` などの OID を数値で書く(5 節の方針と同じ。名前にはしない)。応答が返ってきているので `rtt_us` も付ける。`snmpm` が report をどんな形で返すかは 5 節。
- `timeout` のときは `error` を書かず、`timeout_ms` を書く。

出来事の行:

- Detchi 自身の出来事も、**各機器のファイル**に1行として書く。
  - 行が途切れたとき、Detchi が止まっていたのか、ドロップしたのかを区別できるように。
  - 1日分のファイルだけで、空白の理由が分かる。
  - 背圧によるドロップは機器ごとの書き込みで起きるので、その機器のファイルに書くのが自然。
- Detchi 全体の出来事(起動など)は、機器の数だけ書くことになるが、1日に数行なので量は問題にならない。
- クラッシュや電源断では、止まったことを書けない。起動の行があれば、その前の空白は Detchi が動いていなかったと読める。
- どの機器にも属さない出来事(設定の誤りで起動できない、など)は、記録ではなく標準出力のログに書く。
- 測定の行だけを扱うときは、jq なら `select(.protocol)` で絞る。これを利用者向けの文書に書く。
- 出来事の種類と、共通の項目(`v`、`ts`、`target`、`event`)のほかの項目:

  | `event` | 項目 | いつ書くか |
  | --- | --- | --- |
  | `start` | `version`、`config_hash`、`addr` | 起動したとき。 |
  | `file_opened` | `version`、`config_hash`、`addr` | 日が替わって新しいファイルを開いたとき。起動のときは書かない(`start` が代わりになる)。 |
  | `stop` | `abandoned` | SIGTERM か SIGHUP で止まるとき。`abandoned` は、結果を待たずに打ち切った要求の数(7.9 節)。 |
  | `dropped` | `count`、`first_ts`、`last_ts` | ドロップが収まって書けるようになったとき、まとめて1行。`first_ts` と `last_ts` は落とした行の `ts` の範囲。 |
  | `resolve_failed` | `host`、`error`、`addr` | 引き直しに失敗するたびに書く。起動のときの最初の失敗でも、`start` の後に書く(`errno` が測定の行にしか残らないことにならないように)。`error` の `reason` は `resolve`。`addr` は使い続けているアドレスで、一度も引けていなければ書かない。 |
  | `addr_changed` | `host`、`old`、`new` | 引き直したアドレスが変わったとき。初めて引けたときは `old` を省く。 |
  | `clock_stepped` | `offset_us` | 壁時計が大きく跳んだとき(単調な時計と比べて見つける)。chrony が時刻を合わせる前に起動すると `ts` が跳ぶので、その説明になる。閾値は 1 秒(chrony が少しずつ寄せる調整は拾わず、跳んだときだけ書く)。`offset_us` は跳んだ量で、進んだら正、戻ったら負。見つけ方は 3.1 節(Clock)。 |

  ```json
  {"v":1,"ts":"2026-10-23T21:00:00.000000+09:00","target":"core1","event":"start","version":"0.1.0","config_hash":"sha256:3f9a...","addr":"192.0.2.1"}
  ```

  - `version` は Detchi の版。`config_hash` は設定のフィンガープリント(7.9 節)。`addr` は、その時点で使っているアドレスで、まだ引けていなければ書かない。
  - `start` と `file_opened` のどちらかが必ずファイルの最初の行に来るので、どのファイルも最初の行に Detchi の版と設定のフィンガープリントがある。1日分のファイルだけで読める。
  - `resolve_failed` を状態が変わったときだけでなく、失敗のたびに書くのは、そのほうが単純で、1回を1行にする方針に合うため。DNS が1日止まっても、`resolve_interval` が 5m なら 288 行(約 40KB)。
  - `target_removed`(設定から外された)は候補から外した。設定の反映は再起動だけ(7.9 節)なので、前の設定を覚えておかないと外されたと判断できない。外された機器のファイルは `stop` の行のあとに何も続かないので、そう読める。

### 6.2 ファイルの名前と切り替え

- 機器ごとに1日1ファイル。並びは次のとおり(`<data_dir>` は設定で決める記録の置き場所)。

  ```
  <data_dir>/<target>/<target>-YYYY-MM-DD.jsonl      今日の分
  <data_dir>/<target>/<target>-YYYY-MM-DD.jsonl.gz   過ぎた日の分(zstd なら .jsonl.zst)
  ```

  - 機器の段を上に置く。ある機器の長い期間を取り出すことが多いはずなので。Koitohan のログ(`Hosts/<HOST>/<HOST>.log-YYYY-MM-DD.gz`)とも並びが揃う。
  - 年や月の段は作らない。5 年で1機器 1827 ファイルで、ext4 では問題にならない。段を増やすと、削除のときに空のディレクトリの片付けが増える。
  - ファイル名にも機器の名前を入れる。1つだけダウンロードしても何のファイルか分かるように(Koitohan と同じ)。
  - `<data_dir>` には、二重起動を防ぐロックのファイル `.detchi.lock`(空。3 節)も置く。名前が `.` で始まり `target` の形に合わないので、Housekeeper(6.4 節)と `detchi status`(9.5 節)は触れない。
  - 日付は拡張子の前に置く(Koitohan の `.log-YYYY-MM-DD` とは違う)。`.jsonl.gz` で終われば道具がそのまま使え、名前の順が日付の順になる。今日の分にも日付を付ける。
- `target`(機器の名前)
  - 設定で**必須**。`host` で代用しない(5 年残す記録なので、アドレスを変えても名前が変わらないように)。
  - 形は `^[a-z0-9][a-z0-9._-]{0,62}$`。
    - 英小文字だけにする。ダウンロードした先(Windows、macOS)で、大文字と小文字だけが違う名前がぶつからないように。
    - 先頭の `.` を禁じるので、`.`、`..`、隠しファイルにならない。
    - IPv4 アドレスとホスト名の形は通る。IPv6 アドレスは `:` を含むので通らない(Windows のファイル名に使えない)。
  - 名前の重なりは設定の誤りとして、起動のときに止まる。
- 日付は `ts` のローカル日付(環境変数 `TZ` による)。UTC にすると、日本では朝 9 時で切り替わって分かりにくい。
  - 行は `ts` の日付のファイルに書く。ファイルの日付と中身の日付がいつも合う。
  - ポーリングでは、0 時の直前に送った要求の結果が 0 時を過ぎて届くことがある。前日のファイルは、タイムアウトのいちばん長いものに余裕を足した分だけ開いておき、閉じてから圧縮する。
    - 長さは、その機器の測定のうち、いちばん長い `timeout` に 10 秒を足したもの。ファイルは機器ごとなので、ほかの機器の `timeout` は関わらない。
    - 数え始めるのは、新しい日付の最初の行が届いたとき。そこからの経過を単調な時計のタイマーで測るので、壁時計が跳んでも閉じる時刻はずれない。新しい日付の最初の行は 0 時より後に送った要求の結果なので、前日の行が届きうる間は開いている。
    - 閉じた日付の行と、Writer が起動した日より前の日付の行は書かない。落として数え、`dropped` の行に含める(6.1 節)。閉じたファイルは Housekeeper が圧縮しているかもしれず、開き直すと競合する。起動した日より前のファイルは、起動のときの片付け(下)で Housekeeper が圧縮する。どちらも、壁時計が日をまたいで戻ったときくらいにしか起きない。
  - `file_opened` の `ts` は、そのファイルを開くもとになった行の `ts` にする。Writer が受け取った時刻だと、ファイルの日付と合わないことがあるため(壁時計が跳んだとき)。
  - プッシュ型では `ts` が受け取った時刻(6.1 節)なので、いつも今日のファイルに書く。
  - Detchi が自分で閉じるので、logrotate の `delaycompress` に当たるものは要らない。
- 切り替え、前日分の圧縮、保持期間を過ぎたものの削除は、**Detchi 自身が行う**(logrotate は使わない)。
  - 日付入りのファイル名で直接書くので、名前の変更や開き直しの合図が要らない。
  - Koitohan の側で、`sudo` による logrotate の設定の配置という手作業が増えない。
- 圧縮は `<名前>.jsonl.gz.part` に書いてから rename し、それから `.jsonl` を消す。
  - 圧縮したファイルには、元の `.jsonl` の mtime を写す(`gzip` コマンドと同じ)。稼働の確認(9.5 節)が mtime を最後に書いた時刻として読むため。ダウンロードした先でも、そのほうが自然。
  - 電源断に備えて、rename の前に `.part` を、`.jsonl` を消す前にディレクトリを、ディスクに書き出す(sync)。
  - ファイルをまるごと読まず、少しずつ読んで圧縮する(Raspberry Pi のメモリのため)。
  - 圧縮に失敗したとき(ディスクが一杯など)は、`.part` を消し、`.jsonl` を残して、ログに1行出す。すぐには試し直さない。次の起動のとき、Writer の起動のとき、日に1回の走査(6.4 節)のどれかで拾う。
- 起動のとき
  - 過ぎた日の `.jsonl` が残っていれば圧縮する。圧縮の方式は今の設定(`compression`)に従う。
  - `.part` が残っていれば消して、やり直す。
  - 圧縮したファイルと `.jsonl` が両方あれば(rename の後、`.jsonl` を消す前に止まったとき)、`.jsonl` を正として圧縮し直し、上書きする。圧縮したほうを正として `.jsonl` を消すと、電源断で圧縮したほうが壊れていたときに取り返しがつかない。
  - 今日の `.jsonl` があれば追記する。最後が改行で終わっていなければ(書いている途中で落ちたとき)、改行を1つ足してから続ける。
- ファイルの中の行は結果が届いた順で、`ts` の順ではない(タイムアウトの行は後になる)。並べ替えるなら jq の `sort_by(.ts)`。ただし `ts` を文字列のまま並べて正しいのは、オフセットが変わらない間だけ(夏時間で崩れる)。どちらも利用者向けの文書に書く。

### 6.3 圧縮

- 既定は **gzip**。
  - Erlang 標準の `:zlib` で書ける。
  - Koitohan の利用者作業用コンテナにある `zgrep` で、ログと同じように中身を見られる。
  - ダウンロードした先でもまず読める。
- **zstd もオプションで選べる**。
  - OTP 28 から stdlib に `zstd` モジュールがある。OTP 29.0.1 で `zstd:compress/1` と `zstd:decompress/1` の往復、ストリーム用の `context` / `stream` / `finish` があることを確かめた。
  - どちらの方法で作ったファイルも、zstd コマンド(v1.5.5)の `zstdcat`、`zstdgrep`、`zstd -t` で読めることを確かめた(10 万行のストリーム圧縮を含む)。
  - ストリームの API は、`zstd:stream/2` が `{continue, Out}`、`zstd:finish/2` が `{done, Out}` を返す。`Out` は iodata で、途中は空のこともある。
  - 中身を見るには、読む側に `zstd` コマンド(`zstdcat`、`zstdgrep`)が要る。Koitohan の利用者作業用コンテナに入れるかは、Koitohan の側で判断する。

### 6.4 保持

- 保持期間は設定(`retention_days`)できるようにする。既定は **1827 日**(5 年。365 × 5 + 閏日 2 日。参考:Koitohan のログは 1096 日)。
- **今日の前の `retention_days` 日分を残す。** ファイル名の日付が「今日 − `retention_days`」より前なら消す。今日のファイルは数に入れない(`retention_days: 1` なら、今日と昨日が残る)。
  - 日付はファイル名で見る。mtime は見ない。
- 削除は、設定にない機器(外した機器、名前を変えた機器)のファイルにも及ぼす。そうしないと永久に残る。
  - `<data_dir>` の下を走査し、6.2 節の名前の規則にぴったり合うファイルだけを消す(人が置いたものには触れない)。機器のディレクトリの名前が `target` の形に合い、ファイル名がそのディレクトリの名前で始まり、日付が実在する日(`2026-02-30` は合わない)のものだけ。
  - 拡張子は `.jsonl`、`.jsonl.gz`、`.jsonl.zst` のどれも消す。`compression` を変えても、前の方式のファイルは圧縮し直さずに残し、期間が過ぎたら消す。
  - 空になった機器のディレクトリも消す。ただし、設定にある機器のディレクトリは消さない。Writer はディレクトリを作ってからファイルを開くので、その間に消すと1行落ちるため。
- 走査は、起動のときと、その後は単調な時計で 24 時間ごとに行う(壁時計が跳んでもずれない)。
  - 同じ走査で、過ぎた日の `.jsonl` の取りこぼしも圧縮する。ただし Writer が前日のファイルを開いておく間(6.2 節)に触れないように、昨日より前の日付だけにする。
- **「今日」は壁時計から出し、そのまま信じる。** 壁時計が `retention_days` より先の未来へ合わされた状態で走査が走ると、すべてのファイルが消え、戻せない。既知の制約として受け入れ、利用者向けの文書で注意する(2026-12-25 に決めた)。
  - 危ないのは、時計が狂ったまま Detchi を起動した場合。起動のときの走査がすぐ走る。動いている間に跳んでも、次の走査(24 時間以内)までに直れば何も消えない。
  - 過去へ戻る場合は何も消さない(境の日付も戻るため)。Raspberry Pi で起きやすいのはこちら(RTC がなければ fake-hwclock の時刻で起動する。RTC のバッテリーが切れると 1970 年ごろに戻る)。未来へ跳ぶのは、時刻元の誤り、手で合わせたときの打ち間違いなどで、まれ。
  - 利用者には、時計を正しく保つこと(NTP、バッテリー付きの RTC)と、手で合わせたら起動の前に確かめることを勧める(`docs/operation.md` の「Starting」、`docs/records.md` の「Files」)。
  - 次の案は、一長一短があり、まれな場合のためにコードを増やすほどではないので採らなかった。
    - 日付ではなくファイルの数で残す(新しいほうから `retention_days` 個)。未来へ跳んでも、消えるのは狂っていた日数分で済む。しかし、設定から外した機器のファイルは増えないので消えない。また、時計が過去へ戻ると、書いている最中のファイルの日付がいちばん古くなり、真っ先に消される(開いたまま unlink され、記録が黙って失われる)。
    - 「今日」が `data_dir` のいちばん新しいファイルの日付よりずっと先なら、削除を見送る。しかし、Writer は狂った時計の日付のファイルをすぐ作る(起動のときの `start` の行)。そのため、守れるのはせいぜい起動のときの1回で、それも Writer との競争になる(Housekeeper は優先度が低い)。24 時間後の走査では守れない。
    - 1 回の走査で消す日数に上限をつける(いちばん古い日付から K 日分まで)。被害に上限ができ、古い順に消える。しかし、`retention_days` を減らしたときの削除が追いつくのに日数がかかる。また、再起動を繰り返すと、そのたびに K 日分消える。
  - 未来へ跳んでいた間の記録は、未来の日付のファイルに入る。時計が直った後も、そのファイルは、その日付になるまで圧縮されず、その日付 + `retention_days` まで消えない。その日付が来れば、Writer はそのファイルに追記する。記録は失われないので、手当てしない。
- 量の目安:100 項目を 60 秒ごとに測り、1行を約 150 バイトとすると、1日に約 20MB。gzip で 1/10 程度になるとして、1年で 1GB に届かない。

## 7. 設定ファイルと資格情報

- 設定ファイルは Detchi 専用に作る(Koitohan の FreeRADIUS の `clients.conf` とは定義内容が合わない)。
- 設定ファイルは**1つだけ**(NexPinger は複数を受け付けるが、Detchi では要らない)。

### 7.1 形式

- 形式は **YAML**(NexPinger と同じ)。コメントが書け、Compose を書く Koitohan の利用者にも馴染みがある。
  - 読むのは `yamerl`(0.10)を直接呼んで行う。NexPinger が使う `yaml_elixir` は通さない(2026-10-24 に確かめた)。
    - `yaml_elixir` は、重なったキーを黙って後のほうで上書きし、文書が複数あると最後のものだけを返す。どちらも、知らないキーと同じく黙って意味が変わる事故になる。
    - `yamerl` を `detailed_constr` で呼ぶと、重なったキーを両方残し、文書を分けて返し、どの節点にも行と桁が付く。Detchi は、重なったキーと複数の文書を誤りにし、誤りの位置を行と桁で示す。
  - TOML は、機器と測定の2段の入れ子が `[[targets.probes]]` になって読みにくいので採らなかった。Erlang の項は運用する人に馴染みがなく、JSON はコメントが書けない。
- **知らないキーは誤りとして、起動のときに止まる。** 綴りの誤りで、測るつもりの項目が黙って抜けたまま5年残る、という事故を防ぐ。
- 型は厳しく確かめる。たとえば OID は文字列でなければ誤り(`1.3` と書くと浮動小数点数になる、などの事故を防ぐ)。
- **`yamerl` の構文エラーには、壊れた箇所の値がそのまま入る**(NexPinger の `_build` にある `yamerl` で確かめた。`a: "secretcommunity` で始まる壊れた YAML のエラーに `"secretcommunity b: ["` が入っていた)。そのまま出すと資格情報が漏れるので、行と桁と理由だけを出す。テストで確かめる。
- **キーの名前にも資格情報が入りうる。** `{ version: v2c, community:secret }` のように `:` の後の空白を落とすと、`community:secret` という名前のキーになる(2026-10-24 に確かめた)。そのため、誤りの文には設定ファイルの文字列を一切引かない。知らないキーも、名前ではなく行と桁と、その上の段の位置(`targets[0].snmp` など)で示す。位置に出す名前は、スキーマのキーと、名前の規則(6.2 節)に合った資格情報のプロファイルの名前だけ。
- 誤りは最初の1つで止めず、ファイルの中のすべてを、ファイルの順に出す。形はコンパイラーと同じ `<ファイル>:<行>:<桁>: error: <位置>: <文>`(警告は `warning:`)。

### 7.2 全体の形(たたき台)

```yaml
data_dir: /var/lib/detchi
retention_days: 1827
compression: gzip            # gzip | zstd
resolve_interval: 5m

defaults:                    # 各測定で省略したときの値
  interval: 60s
  timeout: 1s                # ICMP、TCP、UDP
  snmp_timeout: 5s           # SNMP

credentials:
  campus-v2c: { version: v2c, community: "..." }
  core-v3:    { version: v3, user: "...", auth: sha256, auth_pass: "...", priv: aes128, priv_pass: "..." }

targets:
  - name: core1              # 必須。形は 6.2 節
    host: 192.0.2.1          # IP アドレスかホスト名
    family: auto             # ipv4 | ipv6 | auto(NexPinger と同じ)
    snmp:                    # この機器の SNMP の共通の設定
      credential: campus-v2c
      port: 161
    probes:
      - name: ping
        protocol: icmp
      - name: ssh
        protocol: tcp
        port: 22
      - name: dns
        protocol: udp
        service: dns         # dns | ntp | quic(ポートの既定は 53 / 123 / 443)
      - name: if-uplink
        protocol: snmp
        interval: 300s
        timeout: 5s
        oids:                # 1回の要求で取る組(5 節)
          - 1.3.6.1.2.1.1.3.0
          - 1.3.6.1.2.1.31.1.1.1.1.1
          - 1.3.6.1.2.1.31.1.1.1.6.1
```

- キーの名前は記録に合わせる。`name` は記録の `target` と `probe` に、`protocol` は記録の `protocol` にそのまま入る(NexPinger は `type` と書くが、設定は共有しないので記録に揃える)。
- `probes` が空の機器は誤り。測るものがない機器は書き誤りの見込みが高く、稼働の確認(9.5 節)の判定の時間も決まらない。
- `probe` の名前は、機器の中で重ならないこと。形は `target` と同じ規則(6.2 節)。ファイル名には使わないが、規則を1つにしておくほうが説明しやすい。
- SNMP の資格情報は機器の単位で指定する。1台の機器の community は普通1つで、測定ごとに書くと繰り返しになる。
- SNMP の測定1つが1回の要求にあたる(5 節の「OID の組」)。`op` は最初は `get` だけにして、GetBulk や walk は後で足す。
- `defaults` の `timeout` は ICMP、TCP、UDP の測定にだけ当てる。SNMP には `snmp_timeout` を当てる(7.4 節の既定が違うため)。`timeout` を 1 か所で書くと、SNMP まで黙って短くなる、という事故を防ぐ。測定に書いた `timeout` は、どのプロトコルでもそれが勝つ。
- v3 の資格情報の項目(2026-11-17 に決めた)
  - `user`(必須。32 バイトまで。RFC 3411 の SnmpAdminString)、`auth`(`md5`、`sha`、`sha224`、`sha256`、`sha384`、`sha512`)、`auth_pass`、`priv`(`des`、`aes128`)、`priv_pass`。
  - セキュリティレベルは、書いたキーで決まる。`auth` がなければ noAuthNoPriv、`priv` がなければ authNoPriv、両方あれば authPriv。noAuthNoPriv も受け付ける。
  - `auth` と `auth_pass`、`priv` と `priv_pass` は組で書く。`priv` には `auth` が要る。
  - パスフレーズは 8 バイト以上(RFC 3414 の 11.2 節の勧め。net-snmp も同じ下限)。
  - v3 のユーザー名も、資格情報として扱う(行、ログ、`inspect` に出さない)。
- `targets` が空なのも誤り(`probes` が空なのと同じ理由)。
- `host` に IP アドレスを書いたときは、`family` と食い違えば誤り(`ipv6` に IPv4 のアドレスなど)。ゾーンを付けた IPv6 のアドレス(`fe80::1%eth0`)は受け付けない(OTP の解析がゾーンを落とすため)。
- `snmp` の段は、SNMP の測定がある機器では必須。SNMP の測定がない機器に書いてもよい。

### 7.3 時間の書き方

- **単位付きの文字列**で書く(`500ms`、`60s`、`5m`)。単位のない数値は誤り(ミリ秒と秒の取り違えを防ぐ)。NexPinger は単位のないミリ秒だが、Detchi の間隔は分の単位が主になるので変えた。
- `timeout` は `interval` より短いこと(同じ測定の要求が重ならないように)。
- この確かめと NTP の `interval` の警告(4.1 節)が、`defaults` や組み込みの既定値から受け継いだ値で引っかかったときの出し方(2026-12-26 に決めた)。
  - 以前は、測定の位置に出していた。たとえば `defaults.interval: 1s` とすると、`timeout` も `interval` も書いていない測定ごとに `timeout must be shorter than interval` が出て(サンプルでは 7 件)、原因の `defaults` は一度も出てこなかった。値そのものの誤り(`defaults.interval: abc` など)は、もとから書いた場所で1回だけ出る。
  - 既定値を埋めるときに、値の出どころ(測定、`defaults` の位置、組み込み)も持つ。
  - 測定にどちらの値も書いていなければ、`defaults` の側で、受け継いだキー(`timeout` を先に)の位置に1回だけ出し、当てはまる測定の数を添える。測定ごとには出さない。組み込みの既定値どうしは引っかからない(`interval` の 60s に対して 1s と 5s)ので、このとき `defaults` に書いたキーが必ず1つはある。
    - 例:`defaults.interval: timeout (1s, the built-in default of defaults.timeout) must be shorter than interval (1s); 3 probes set neither timeout nor interval`
    - SNMP の測定は `snmp_timeout` を受け継ぐので、同じ `defaults.interval` に、ICMP などの分と SNMP の分が別の行で出ることがある。
  - 片方を測定に書いていれば、測定の側で、書いたキー(`timeout` を先に)の位置に出し、もう片方の出どころを文に書く。位置の項(`targets[0].probes[1].interval` など)も、指したキーに合わせる(以前は、`interval` を指していても `.timeout` だった)。
    - 例:`targets[0].probes[1].interval: timeout (4s, from defaults.timeout on line 3) must be shorter than interval (2s)`
  - 文に出す値は、Detchi がミリ秒の数から書き直したもの(`1000ms` と書いても `1s`)。行番号とともに Detchi が作った値なので、ファイルの文字列を引かない決まり(7.1 節)に反しない。
  - NTP の警告も同じ。`defaults.interval` を受け継いだ NTP の測定の分は、`defaults.interval` の位置に1回だけ、測定の数を添えて出す(`interval is shorter than 8s for 2 NTP probes that set no interval; ...`)。
- 6.2 節の「前日のファイルを開いておく時間」は、機器ごとに、その機器の測定のいちばん長い `timeout` から決まる。

### 7.4 既定値(案)

| 項目 | 既定 | 理由 |
| --- | --- | --- |
| 設定ファイルの場所 | `/etc/detchi/detchi.yml`。環境変数 `DETCHI_CONFIG` で変えられる。 | Koitohan は tmpfs へ写してから降格する(9.1 節)ので、場所を変えられる必要がある。 |
| `data_dir` | `/var/lib/detchi` | FHS に沿う。コンテナではここをマウントする。 |
| `interval` | 60s | 6.4 節の量の見積もりと同じ。 |
| `timeout` | RTT は 1s(`defaults.timeout`)、SNMP は 5s(`defaults.snmp_timeout`) | SNMP は機器の CPU 次第で遅い。 |
| SNMP の再送 | 0 回 | 再送するとロスが記録に表れない。失敗も1行として残す方針(6.1 節)に合う。v3 の時刻の同期での送り直しは、再送ではない(5 節)。 |
| `resolve_interval` | 5m | 7.6 節。 |

### 7.5 測る時刻の分散

- すべての測定が同じ瞬間に始まらないように、Detchi が自動で始まりをずらす。設定の項目にはしない。
- 測定ごとに、位相を `erlang:phash2({機器の名前, 測定の名前}, interval)`(ミリ秒)で決め、**壁時計(UNIX 時刻)が `interval` の倍数に位相を足した時刻**に測る。
  - 位相は名前から決まるので、再起動しても同じ時刻に測る。記録を日をまたいで並べたり、機器どうしを比べたりするときに揃う。ランダムや起動の時刻を起点にすると、起動のたびに変わる。`phash2` の値は ERTS の版や機械によらない(OTP の文書による)。
  - 測定がたくさんあれば、ハッシュでほぼ均等に散らばる。偶然重なることはあるが、それは受け入れる。
  - 起動してから最初に測るまで、最大で `interval` かかる(SNMP の 300s なら最大 5 分)。起動のときは `start` の行が書かれるので、稼働の確認(9.5 節)では止まっていると判定されない。
- 壁時計で揃えるのは最初の回だけ。その後は単調な時計で、前の予定に `interval` を足していく(ずれを溜めない)。壁時計が跳んでも間隔は保たれ、位相が壁時計からずれるだけ。次に起動すれば揃い直す。
- 予定に遅れたとき(GC や負荷で、予定の時刻を過ぎてから動いたとき)は、すぐに測り、次の予定はその回の予定に `interval` を足したもの。1回分以上遅れたときは、過ぎた回は飛ばし、まとめて送らない。飛ばしたことは行に書かない。

### 7.6 ホスト名の解決

- `host` が IP アドレスなら解決しない。
- ホスト名なら、**一定の間隔(`resolve_interval`)で引き直す**。
  - 起動のときだけ引く(NexPinger の方法)と、5年動かし続ける間にアドレスが変わっても、再起動するまで追従できない。
  - 測るたびに引くと、DNS が止まったときに、機器が生きていてもすべての測定が失敗する。測りたいのは機器であって DNS ではない。
- 引き直しに失敗したら、前のアドレスで測り続ける。失敗とアドレスの変化は、出来事の行(`resolve_failed`、`addr_changed`)に書く。測定の行には実際に送った `addr` があるので、何を測ったかは後から分かる。
- 起動のときに一度も引けなかった機器は、起動を止めずに(DNS が1つ止まっただけで全体が動かなくならないように)、`status` が `error` の行を書きながら引けるまで再試行する。その行には `addr` を書かない(6.1 節)。
  - 引けるまでの再試行は、`resolve_interval` より短い間隔で始める。10 秒から始めて倍にしていき、`resolve_interval` で止める(10s、20s、40s、80s、160s、5m)。`resolve_interval` で再試行すると、DNS が戻ってから最大 5 分測れないため。設定の項目にはしない。
  - 前の起動で使っていたアドレスは使わない。DNS が止まっている間に起動すると、DNS が戻るまで測れないが、それは受け入れる。
  - 記録のいちばん新しいファイルから前のアドレスを拾い、引けるまで仮に使う案も考えた。設定の `host` を書き換えたあとに古いアドレスを拾わないよう、`start` の行に `host` を足して一致を確かめる必要があり、採らなかった。
- TTL には従わない。Erlang の普通の名前解決(`:inet.getaddrs`。`/etc/hosts` も見る)は TTL を返さず、TTL を返す `inet_res` は `/etc/hosts` を見ないため。
- **名前に複数のアドレスがあれば、今使っているアドレスが答えに残っている限り、それを使い続ける。** 残っていなければ、答えの最初のアドレスに替える。
  - `:inet.getaddr`(最初の1つだけを返す)で引くと、ラウンドロビンの DNS では引き直すたびに `addr_changed` が出て、測る相手も替わるため。`:inet.getaddrs` で全部を引く。
  - 起動のときと、一度も引けていなかった機器が初めて引けたときは、答えの最初のアドレスを使う。
- `family` の `auto` は、A を引き、A がなければ AAAA を引く(NexPinger と同じ)。
  - AAAA を引くのは、A の答えが `nxdomain` のときだけ。`timeout` などで A を引けなかったときは、AAAA に行かずに失敗とする。DNS が一時詰まっただけで IPv6 に移らないように。
  - OTP の普通の名前解決(`lookup` が `native`)は、名前があって A がない場合(NODATA)も `nxdomain` を返す(2026-10-26 に `ipv6.google.com` で確かめた)。そのため、この場合も AAAA に行く。
  - A も AAAA もなければ、AAAA を引いたときの誤りを書く。
  - 引き直しで A が消えて AAAA だけになれば IPv6 に移り、A が戻れば IPv4 に戻る(`addr_changed` に出る)。それは受け入れる。
- 引き直しの時刻は、機器ごとにずらさない。
  - 起動のときに全機器が一度に引くので、その後もほぼ同時に引き直す。それでも、一度に出る問い合わせの数は起動のときと同じ(機器の数。`auto` で A のない機器は2つ)。
  - 起動のときにまとめて引くことを受け入れるなら、引き直しだけをずらす意味はない。起動のときをずらせば、その分だけ測り始めが遅れる。
- 1回の問い合わせは 5 秒で打ち切る(`:inet.getaddrs/3` のタイムアウト。誤りは `timeout`)。`auto` で A と AAAA を引くと最大 10 秒。
  - Resolver は exit を捕まえないので、引いている途中でも、止まれと言われればすぐ止まる。打ち切るのは、引き直しが長く詰まらないようにするため。

### 7.7 同じ測定の繰り返し

- 機器が多いと、同じ `probes` の並びを何度も書くことになる。最初の版では Detchi の側では何もせず、YAML のアンカー(`&名前` で名前を付け、`*名前` で参照する)を使ってもらう。

  ```yaml
  x-switch-probes: &switch
    - { name: ping, protocol: icmp }
    - { name: ssh,  protocol: tcp, port: 22 }
  targets:
    - { name: sw1, host: 192.0.2.11, probes: *switch }
    - { name: sw2, host: 192.0.2.12, probes: *switch }
  ```

  - アンカーを置くための上の段のキーは、**`x-` で始まる名前**にする(例の `x-switch-probes`)。`x-` で始まるキーは知らないキーとして扱わず、無視する(Compose の拡張フィールドと同じ)。使い勝手は、実際に運用してから見直す。
- `yamerl` では `&` と `*` は使えるが、マージキー(`<<: *名前`)は展開されず、`"<<"` という普通のキーになることを確かめた。知らないキーとして誤りになるので、黙って違う意味にはならない。
- **`yamerl`(0.10)は、flow の形の集まり(`&名前 [1, 2]`、`&名前 {a: 1}`)に付けたアンカーを、集まりではなく中の最初のスカラーに付けてしまう**(2026-10-24 に確かめた。`*名前` が `1` や `a` になる)。block の形の集まり(上の例のように、`&名前` の次の行から `- ...` と書く)とスカラーでは正しく動く。Detchi は、字句を読んで flow の集まりに付いたアンカーを見つけ、block の形で書くよう求める誤りにする。flow の集まりの中の要素に付けたアンカー(`[&名前 1]`)は正しく動くので、受け付ける。利用者向けの文書に書く。
- 一部だけを上書きしたい(この機器だけ間隔を変える、など)要望が出たら、資格情報と同じように名前付きの「測定の組」を定義して参照する形を足す。

### 7.8 資格情報

- SNMP の資格情報は**設定ファイルに直接書く**。
  - 理由:community や v3 の資格情報は、機器の側に設定した値に合わせて書くもので、Koitohan が生成するパスワード(`secrets/`)とは性格が違う。`clients.conf` の共有シークレットと同じ扱いにする。
  - `secrets/` に分ける案は、生成物でない値が `make secrets` の前提と混ざるので採らなかった。
- **名前付きの資格情報(プロファイル)**を `credentials` に定義し、機器の `snmp.credential` から名前で参照する(7.2 節)。

- 資格情報を、記録(JSON Lines)、エラーのメッセージ、ログのどこにも出さない。テストで確かめる。
  - 秘密(community、v3 のユーザー名、`auth_pass`、`priv_pass`)は、それを返す関数(`fn -> secret end`)に包んで持つ(`Detchi.Config.Credential.new/1`。取り出すのは `reveal/2`)。2026-12-26 に決めた。
    - 理由:それまでは、`Credential` の `Inspect` の実装だけで伏せていた。Logger(Elixir の translator)を通す報告は `inspect` で整形するので伏せられるが、Erlang の `~p` で直に整形すると community がそのまま出た(2026-11-14 と 2026-12-26 に確かめた)。資格情報は、プロセスの状態、子の仕様、例外の中に入り、それを整形するのが Elixir か Erlang かは Detchi が決められない。
    - 関数なら、`~p` でも `inspect` でも `#Fun<...>` としか出ない。OTP の `ssl` が、パスワードを関数でも受け取るのと同じ手。`==` は中身で比べるので、テストで比べられる。関数はモジュール属性に入れられない(コンパイル時に escape できない)ので、テストでは `Credential.new/1` で作る。
    - `snmpm` に渡す値(community、鍵)は、`snmpm` が自分の表に持つ。そこは Detchi の手の外。クラッシュダンプには関数の中身も入る(3 節。既定では書かない)。
  - 資格情報が通る道も減らした(2026-12-26)。Housekeeper には `Config` を丸ごと渡さず、要る4つ(`data_dir`、`retention_days`、`compression`、機器の名前)だけを渡す。Application の環境の `Config` は、`start/2` で読んだら消す。Targets の下(Resolver の `snmpm` への登録、SNMP の Probe)には資格情報が要るので届く。
- 設定ファイルを人に見せると資格情報も漏れることを、文書に注意として書く。
- 通信路を平文で流れるもの(v2c の community、v3 のユーザー名、authPriv でなければ値)と、`host` がホスト名なら名前解決の答えを信用してそのアドレスへ community を送ることも、利用者向けの文書(`docs/configuration.md` の「Credentials and safety」)に注意として書く(2026-12-23)。

### 7.9 設定の反映

- 最初の版では、設定を変えたら**再起動する**(プロセスやコンテナを起動し直す)。再読み込みは、要望が出たら検討する。
  - Koitohan では、設定ファイルを root のうちに tmpfs へ写してから降格する(9.1 節)。降格した Detchi は元のファイルを読めず、写しは古いままなので、再読み込みには Koitohan の側で写し直す仕組みが要る。Koitohan では `docker compose restart` が自然。
  - 再起動の間の空白は、`stop` と `start` の行(6.1 節)で Detchi が止まっていたと分かる。BEAM の起動は数秒なので、60 秒間隔なら欠けても1回分。
  - 再読み込みは重い。機器と測定の増減と変更(間隔を変えたときの位相。7.5 節)、`data_dir` や `compression` の変更、`snmpm` への登録し直し(v3 は鍵の作り直し)、読み直した設定が誤っていたときの別の経路(起動のときのように止まるわけにいかない)を抱える。
- SIGHUP では読み直さない。再読み込みと誤解されないように、文書に「再起動してください」と書く。
- SIGTERM では正常に止まる。SIGHUP でも同じように止まる。`stop` の行を書き、ファイルを閉じてから終わる。`docker stop` の猶予(既定 10 秒)に収まるように、応答を待っている要求は待たずに打ち切り、その結果の行は書かない。
- **設定を確かめるだけのコマンド**を用意する(例:`detchi check-config`)。`restart: unless-stopped`(9.1 節)の下では、誤った設定で再起動すると起動と停止を繰り返し、その間は何も測れない。再起動の前に確かめられるようにする。エラーの出し方は 7.1 節と同じ(資格情報を出さない)。
  - 読むのは設定ファイルだけ。`data_dir` があるか、書けるかは見ない。ホスト名も引かない(4.1 節と同じく、引き直しで変わるため)。
  - 誤りは標準エラー出力に出し、最後に `<ファイル>: N errors` の行を出す。終了コードは 1。
  - 誤りがなければ、警告(4.1 節の NTP の間隔)を標準出力に出し、`<ファイル>: ok (N targets, M probes)` の行を出す。終了コードは 0。
  - 使い方の誤り(知らない選択肢、余分な引数)は終了コード 2(`detchi status` と同じ。9.5 節)。
- `start` の行に**設定のフィンガープリント**(ハッシュ)を添える。どの時点で設定が変わったかを、記録から追えるように。
  - 範囲は、**その機器の定義だけ**(省略した値は既定値で埋めたもの)。資格情報と、資格情報のプロファイルの名前は除く。
  - ファイル全体のハッシュにしないのは、`public` のような弱い community が総当たりで当てられるため。資格情報を除くので、入力に秘密は含まれない。
  - 項目の名前は `config_hash`。値は方式の名前を前に付けた SHA-256 の16進(`"sha256:3f9a..."`。64 桁を切り詰めない)。方式を変えても見分けられる。
  - 正規化:機器の定義(既定値で埋めたもの)を、キーを並べた、空白のない JSON にする。
    - 時間はミリ秒の整数に直す(`60s` と `1m` は同じフィンガープリントになる)。
    - `probes` は名前の順に並べる(並びは測り方に影響しないので、入れ替えただけでは変わらない)。
    - `oids` は順序を保つ(varbinds の順序に表れる)。
    - キーは設定と同じ名前にする。ただし時間は `interval_ms` と `timeout_ms` にする(記録の `timeout_ms` と同じく、単位を名前に表す)。値のない項目(ICMP の `port` など)は書かない。
    - 資格情報のプロファイルからは、SNMP の版(`snmp.version`)だけを含める。版は測り方を変え、秘密でもない(記録の行にも書く)。
    - 含めるのは、機器の `name`、`host`、`family`、`snmp`(`port` と `version`)、`probes`。`host` から引いたアドレスは含めない(引き直しで変わるため。`start` の行の `addr` に書く)。全体の項目(`data_dir`、`compression` など)も含めない。
    - たとえば、7.2 節の例の `core1`(`dns`、`if-uplink`、`ping`、`ssh` の順になる。`oids` は略した):

      ```json
      {"family":"auto","host":"192.0.2.1","name":"core1","probes":[{"interval_ms":60000,"name":"dns","port":53,"protocol":"udp","service":"dns","timeout_ms":1000},{"interval_ms":300000,"name":"if-uplink","oids":["1.3.6.1.2.1.1.3.0",...],"protocol":"snmp","timeout_ms":5000},...],"snmp":{"port":161,"version":"v2c"}}
      ```
  - Detchi の版が上がって既定値やキーが変わると、設定を変えなくてもフィンガープリントは変わる。測り方が変わったということなので、それでよい。`start` の行の `version` で、どちらで変わったかが読める。文書に書く。
  - `detchi check-config --fingerprints` で、機器ごとのフィンガープリントと正規化した JSON を出す。フィンガープリントが変わったとき、何が変わったかを手元で比べられる。
    - 誤りがなければ、警告のあと、`<ファイル>: ok ...` の行の前に、機器ごとに `<機器> <フィンガープリント>` と `<機器> <正規化した JSON>` の2行を、設定の順に標準出力に出す。どの行も機器の名前で始まるので、2つの設定の出力を `diff` で比べたり、`grep` で1台だけ取り出したりできる。
    - 誤りがあれば、`--fingerprints` を付けないときと同じ出力にする(フィンガープリントは出さない)。
    - 資格情報は正規化した JSON に入らないので、この出力にも出ない。

## 8. 配布、文書、ライセンス

- 配布の形は、**ソースのタグ**と、**Docker Hub のイメージ** `cayenneryo/detchi`(amd64 と arm64)。どちらも 2026-11-16 に決めた。
  - イメージは、リリースのタグ(`v0.1.0` など)を push したときだけ、GitHub Actions(`.github/workflows/docker.yml`)がビルドして push する。`main` への push では出さない(未完成のものを公開しない)。
  - イメージのタグは `0.1.0`、`0.1`、`latest`。`0` は付けない(1.0 より前は、0.x の間で互換を約束しないため)。プレリリース(`v0.2.0-rc.1`)には、それ自身のタグだけを付ける。
  - git のタグが `mix.exs` の `version` と食い違えば、ワークフローは止まる。`detchi --version` と記録の `start` の行に出るのは `mix.exs` の版なので、イメージのタグと揃える。
  - git のタグは `v` 付き(`v0.1.0`。Koitohan、NexPinger と同じ)、イメージのタグは `v` なし(`0.1.0`。Docker の慣例と `docker/metadata-action` の既定に合わせる)。
  - Docker Hub のユーザー名は、リポジトリの Variables の `DOCKERHUB_USERNAME` に置く。そのユーザーのアクセストークン(読み書き)は、Secrets の `DOCKERHUB_TOKEN` に置く(Docker の文書の例と同じ)。ユーザー名は秘密ではないうえ、Secrets に置くとログで伏せられ、イメージの名前の中まで `***` になって読みにくい。トークンを扱うので、ワークフローのアクションはタグではなくコミットの SHA で固定する。
  - arm64 のためにランナーで QEMU を使う。escript は BEAM のコードだけ(Detchi にも依存先にも NIF がない)で、アーキテクチャによらないので、ビルドの段は `FROM --platform=$BUILDPLATFORM` でランナーの上で1回だけ動かす。エミュレーションで動くのは、実行の段の `apk add` だけ。
  - 依存に NIF を持つものを足すときは、この前提が崩れる。ビルドの段を `$BUILDPLATFORM` に固定するのをやめること。
  - `mix test` は、`test.yml` が PR と main への push で動かす(2026-12-23 に決めた。それまではワークフローでテストを動かさず、手元だけで動かしていた)。リリースの前に手元でも動かす。
    - Erlang と Elixir は、Dockerfile のビルドの段と同じ版(OTP 28、Elixir 1.20)。
    - escript のテスト(`:escript`。既定では除外)も動かす。
    - 外部のネットワークを使うテスト(`:network`)は外す。最初のルーターが Time Exceeded を返すこと、TEST-NET-1 への送信が黙って捨てられることを前提にしていて、ホストされたランナーのネットワークには当てにできないため。手元では既定で動く。
    - ICMP のソケットを使うテスト(`:icmp`)のため、`net.ipv4.ping_group_range` を `0 2147483647` にしてから動かす。
  - ICMP のソケットを開けない環境では、`test/test_helper.exs` が `:icmp` のテストを外し、理由を標準エラー出力に出す。ただし、環境変数 `CI` があれば外さない(GitHub Actions は `CI` を設定する)。ワークフローで ICMP のテストが黙って外れて、通ったように見えるのを防ぐため。
    - ExUnit では、`--include` が除外に勝つ。`--include escript` を付けると、`:icmp` で外したはずの escript のテストが戻ってくる。そこで、escript のテストは ICMP のソケットが要らない設定で動かす(ICMP の測定を入れない)。
  - イメージのメモリのチェック(`test/image/check-memory.sh`)も、ワークフローで動かす(0.2.1 から)。
    - `ulimit -n` が巨大な条件(`--ulimit nofile=1073741816:1073741816`)で、`--version`、`check-config`、`status -q`、`run`(10 秒)をコンテナ1つずつで動かす。
    - それぞれの cgroup の `memory.peak` が 200MB を超えたら失敗にする(3 節の `+Q`)。
    - 終了コードも確かめる(2026-12-25 から)。`--version` と `check-config` は 0、`status -q` は 1(記録がないので、どの機器も `stale`)。違えば失敗にし、コマンドの出力を標準エラー出力に出す。
      - `run` は、裏で起動して 10 秒後に SIGTERM を送り、終了コードが 0 であることを確かめる。起動できなければ(`flock` がないなど。3 節)、すぐに 1 で終わり、SIGTERM を送れないので失敗になる。
      - それまでは終了コードを見ていなかった。`run` は `timeout -s TERM 10 detchi run` で動かしていて、起動できなくても気づかなかった。
    - コンテナの中の `ulimit -n` が 1073741816 にならないときは、確かめたことにならないので、失敗にする。
    - ホストの `fs.nr_open` が 1073741816 以上であることが要る。これを超える `ulimit -n` は、どのプロセスにも設定できない(runc が `error setting rlimit type 7: operation not permitted` で止まる)。
      - systemd のホストでは上がっているが、カーネルの既定は 1048576 で、GitHub のランナーもそうだった(2026-11-29)。
      - ワークフローでは、チェックの前に `sudo sysctl -w fs.nr_open=1073741816` を動かす。スクリプトは、足りなければ理由を出して止まる。
    - `image-check.yml` が PR と main への push で動かす。`docker.yml` も、push の前に同じチェックを動かす。手元でも、Docker があれば `test/image/check-memory.sh <イメージ>` で動かせる。
  - 静的解析の Credo と Dialyzer(dialyxir)も、`test.yml` の別のジョブ(`lint`)で動かす(2026-12-26 に決めた。それまでは使っていなかった)。リリースの前に手元でも `mix credo` と `mix dialyzer` を動かす。
    - どちらも開発用の依存(`only: [:dev, :test]`)。Dockerfile は `mix deps.get --only prod` なので、イメージには入らない。
    - Credo は既定のモード(`--strict` ではない)。`.credo.exs` で、ネストの深さの上限を 2 から 4 に、循環的複雑度の上限を 9 から 10 に上げる。入れた時点のコードに合わせたもので、超えた 11 か所は、関数に切り出すより今の形のほうが読みやすいと判断した。`--strict` で増える指摘(alias の並び順など)は採らない。
    - Dialyzer は既定のフラグ。`unmatched_returns` などを足すと 17 件出たが、`:ets.new` や `File.rm` の戻り値をわざと捨てている箇所と、型が少し広いだけの箇所で、不具合はなかった(2026-12-26)。
    - 入れた時点で Dialyzer が出した警告は、どちらも OTP の `snmp` の型の誤りから来ていた。`agent_info/2` の `taddress`(5 節)はコードを直した。`snmpm_conf` の `write_*_config` は型では `ok` しか返さないが、ファイルを開けないと `{error, Reason}` を返す。これを受ける節は残し、その関数だけ `@dialyzer {:no_match, ...}` で警告を抑える。
    - PLT(Erlang と Elixir の分、依存の分)は `_build/plts` に置く(`mix.exs`)。ワークフローは、OTP と Elixir の版、`mix.lock` をキーにしてキャッシュする。作るのに数分かかるので、解析で警告が出ても PLT は保存されるよう、解析の前に保存する。
- リポジトリに **`Dockerfile`** を置く(2026-11-16 に決めた)。タグを取ってきて `docker build` すれば、そのまま動かせる。
  - 当初は、利用する側(Koitohan など)の Dockerfile がタグから escript をビルドする想定だった。Raspberry Pi で単独で常時動かすことになり、そのたびに Dockerfile を書く手間をなくすため、Detchi の側に置くことにした。利用する側は、これを使っても、自分で書いてもよい。
  - 多段のビルド。前の段(`elixir:1.20-otp-28-alpine`)で escript をビルドし、実行の段(`erlang:28-alpine`)へ写す。escript は ERTS を含まないので、素の Alpine では動かない。どちらのイメージも amd64 と arm64 に対応しているので、Raspberry Pi 5 の上でそのままビルドできる(2026-11-16 に、Raspberry Pi 5 でビルドと動作を確かめた。ビルドは土台のイメージがあれば約 20 秒、イメージは約 90MB)。
  - 実行の段には `tzdata` を入れる(9.1 節)。
  - ユーザー `detchi`(**uid 1000**、gid 1000)で動かす(9.1 節、9.2 節)。root で起動して降格する形(9.1 節)は Koitohan の流儀なので、必要なら Koitohan の側のイメージで足す。
  - `/var/lib/detchi` を uid 1000 の持ち物で作っておく。名前付きのボリュームを当てたとき、その持ち主が引き継がれる。
  - **`HEALTHCHECK` は入れない。** 入れるかは利用する側で判断する(9.5 節)。Compose の例には入れる。
    - 例の間隔は 5 分(0.2.1 から。それまでは 60 秒)。確かめるたびに VM を1つ起動する(約 60MB、起動の CPU も使う)ので、Raspberry Pi には毎分では軽くない。素の Docker は unhealthy でも起動し直さないので、気づくのが遅れても実害は小さい。
  - Compose の例に `ulimits: nofile: 65536` と `mem_limit` / `memswap_limit: 512m` を入れる(0.2.1 から)。Detchi は `+Q` で自分を守るが(3 節)、コンテナのほかのプログラムが同じ問題に当たることがある。メモリの上限があれば、1つのコンテナがホストを巻き込まない。
  - `.dockerignore` で、ビルドに要るもの(`mix.exs`、`mix.lock`、`lib/`)だけを渡す。`_build`、`deps`、手元でビルドした `detchi` が入らない。
  - Compose の例は、利用者向けの文書(`docs/operation.md`)に置き、ファイルとしては置かない。設定と記録の置き場所は使う人ごとに違うため。
- **土台のイメージの更新**(2026-12-27 に決めた)
  - `FROM` のタグは、Elixir のマイナー版と OTP のメジャー版までを指定する。パッチ版やダイジェストでは固定しない。
    - パッチ版の更新は、`Dockerfile` を変えなくても、リリースのときに入る(`docker.yml` は `pull: true` でビルドする)。
    - Alpine の版は `erlang:28-alpine` が決める。マイナー版が上がるときも、`Dockerfile` を変えずに入る。
    - 公開したイメージは、次のリリースまで変わらない。リリースのたびに、土台の Elixir、OTP、Alpine の版と EOL を確かめる。
  - Detchi に影響するセキュリティの修正(OTP、Alpine、Elixir)は、次のリリースを待たない。土台のイメージに修正が入ったことを確かめ、Detchi のパッチ版を上げてリリースする。Detchi が使わない部分の修正(OTP の `ssh` など)は、次のリリースに入ればよい。
  - Elixir と OTP の版は、別々のプルリクエストで上げる。OTP は実行の環境も変わるので、問題が出たときに原因を分けられるようにするため。
    - 使っている版の EOL より前に上げる。EOL を過ぎると、ビルドし直してもセキュリティの修正が入らない。
    - Elixir 1.19 が対応するのは OTP 28 までなので、OTP 29 に上げる前に、先に Elixir を 1.20 に上げた(2026-12-27)。
    - OTP を上げるときは、2つの `FROM` を同時に変える。新しい OTP でビルドした escript は、古い OTP では読み込めないことがある(3 節)。
    - `test.yml` の版(`test` と `lint`)と、文書の記述も合わせる。
    - `mix.exs` の `elixir: "~> 1.19"`、`Detchi.CLI` の `@min_otp`、README の「OTP 28 以上」は最低の要件なので、イメージに合わせて上げなくてよい。
  - 手元で確かめるときは、`docker build --pull` でビルドする。`--pull` がないと、手元に残っている古い土台が使われることがある。
- 文書
  - README と利用者向けの文書は、`<名前>.md`(英語)と `<名前>.ja.md`(日本語)の対にする(Koitohan と同じ)。
  - 本書(基本設計書)は日本語だけ(Koitohan の `docs/basic-design.md` と同じ)。
  - コードのコメントは英語。
- ライセンスは **Apache License 2.0**(Koitohan、NexPinger と同じ)。README には NexPinger と同じく、アイスクリームの要求を含める。

## 9. Koitohan との関係

Detchi は Koitohan に依存しない**汎用**のものにする。Koitohan 固有の制限(行き先の絞り込みなど)は、Koitohan の側のイメージで足す。

Koitohan は、Detchi がリリースされたら組み込む予定で、組み込みは Koitohan のリポジトリで行う。Detchi の側では、次のことを満たしておくと組み込みやすい(Koitohan の CLAUDE.md と `docs/basic-design.md` の方針から)。どれも Koitohan に限らず、コンテナとして素直な性質でもある。

### 9.1 コンテナとして

- Koitohan はタグで固定して取り込む(FreeRADIUS のイメージを `FROM` のタグで固定しているのと同じ)。
- Raspberry Pi 5(aarch64)で動くこと。ベースは Alpine が Koitohan のほかのイメージと揃う。
- Koitohan は全コンテナに次の設定を付けている。これらの下で動くこと。
  - `read_only: true`(ルートファイルシステムは読み取り専用。書くのは tmpfs と記録の置き場所だけ)
  - `security_opt: no-new-privileges:true`(setuid やファイルケーパビリティに頼らない)
  - 環境変数 `TZ`(Alpine なら `tzdata` が要る)
- Detchi は、記録の置き場所のほかに、一時ディレクトリ(`TMPDIR`、なければ `/tmp`)に書く。`snmpm` の設定のファイルを起動のときに書き出すため(5 節)。`read_only: true` の下では、`/tmp` を tmpfs にする。
- root 以外で動く。Koitohan は、root で起動して自分で降格する形をとっている。
  - 設定ファイル(資格情報を含む、0600)は、root のうちに tmpfs へ写してから降格する形が Koitohan の流儀(OpenLDAP、OpenSSH の証明書と同じ)。
- ログは標準出力へ(`docker compose logs` で見る)。
- 致命的な誤り(設定の誤りなど)では理由を出して止まる。Koitohan は `restart: unless-stopped` で起動し直させる。

### 9.2 記録の置き場所と見せ方

- 記録は Koitohan の利用者作業用コンテナ(OpenSSH)に読み取り専用でマウントし、ユーザーが `scp` / `sftp` でダウンロードする。
  - **すべてのロール**(`admin`、`operator`、`readonly`)に見せる。`readonly` は状態を見るロールで、同じ値は機器の `show` でも見られる。ログ(`/logs/Hosts`)と同じ扱い。文書に「収集したものはすべてのロールが読める」と書く。
  - ユーザーは LDAP の uid(10000 以降)で入るので、ディレクトリは 0755、ファイルは 0644 で作ること(Koitohan の syslog-ng の `dir-perm` と同じ理由)。
- Docker ホストのユーザーが uid 1000 であることを、Koitohan はほかでも前提にしている(syslog-ng の `PUID`)。記録を書く uid も揃えると扱いやすい。
- バックアップ(Koitohan の `bin/backup.sh`)には、記録は入れない見込み(ログを入れないのと同じ)。設定ファイルは入れる(`clients.conf` と同じ)。

### 9.3 ネットワーク

- Detchi は、Koitohan で初めて**Koitohan から機器へ出ていく**サービスになる(ほかは機器から届くのを受ける)。
- Koitohan の側で、Detchi のコンテナをほかのコンテナのネットワーク(FreeRADIUS などのデフォルトのネットワーク、OpenLDAP の `openssh` のネットワーク)に入れず、行き先を `DEVICE_NETWORKS` に絞る予定。
  - 絞り方は Koitohan の FreeRADIUS や tftpd-hpa と同じく、Koitohan の側で `entrypoint.sh` を足したイメージ(`koitohan/detchi`)を作り、nftables で入れることになる見込み。
- Detchi が動いている間ずっと待ち受けるのは、SNMP のマネージャーの UDP のポート(OS が選ぶ番号)だけ(測定のソケットは1回ごとに開いて閉じる)。登録した機器以外からのものは、Detchi が自分で捨てる(5 節の受信のフィルター)。nftables で入ってくるものも絞れば、ログや CPU が使われる前に落とせるが、なくても困らない。

### 9.4 任意のサービスとして

- Koitohan の chrony と同じく、Compose の profile で有効にするかを選べるようにする予定。

### 9.5 稼働の確認

- Koitohan の `bin/check_services.sh` は、各サービスを**コンテナの中から、そのコンテナにあるコマンドで**実際に使ってみて判定する。コンテナが動いているかは、別に確かめている。
- Detchi には、**記録を見て稼働を確かめるコマンド** `detchi status` を用意する。
  - 名前は `systemctl status` と同じく「動いているか」を尋ねるものとして通じる。`check-config` に揃えた `check-records` は、何を確かめるのかが伝わりにくいので採らなかった。
  - escript のサブコマンドとして動く(3 節)。
  - Detchi が使えているとは、記録が書かれ続けていること。失敗も1行として残す(6.1 節)ので、機器が応答しなくても行は書かれる。最近書かれていれば、Detchi は動いていて、測っている。
  - 動いている Detchi とは通信しない。設定と `<data_dir>` を読むだけの、1回だけ動くコマンドにする(`detchi check-config` と同じ形。7.9 節)。
    - 待ち受ける口を増やさずに済む。ほかの案は採らなかった。Unix ソケットは実装が増える。Erlang の分散(リリースの `rpc` など)は、cookie を持つと何でも実行できるうえ、epmd も要る。HTTP は、Detchi が出ていくだけのサービス(9.3 節)であることに合わない。
    - Detchi が止まっていても、固まっていても、「書かれていない」として同じに表れる。区別は要らない。
    - ドロップなどの内部の出来事は出来事の行(6.1 節)に出るので、内部の状態を尋ねる口がなくても困らない。
  - 設定にある機器ごとに、最後に書いた時刻を出す。外した機器のディレクトリは残っている(6.4 節)が、見ない。
    - 時刻はファイルの mtime で見る。最後の行の `ts` は観測を始めた時刻で、行は届いた順に並ぶ(6.2 節)ので向かない。
    - 機器のディレクトリで、6.2 節の名前の規則に合うファイル(拡張子は問わない。`.part` は除く)のうち、**日付の新しい2つ**の mtime の大きいほうを、最後に書いた時刻とする。
      - 数えるのはファイルではなく日付。同じ日付の `.jsonl` と圧縮したファイルが並ぶこと(圧縮の途中で止まったときなど)があるので、新しい2つの日付に当たるファイルをすべて見る。
      - 一覧を取ってから mtime を見るまでの間に、Housekeeper の圧縮で `.jsonl` が消えることがある。mtime を見るときにファイルがなければ、一覧から取り直す。
      - 0 時の直後は、今日のファイルがまだなく、前日の分が遅れて届いた結果で更新されていることがある。
      - 「今日と前日の `.jsonl`」とすると、`interval` が長い(1h など)とき、前日の分が圧縮されてから今日の最初の行が書かれるまで、どちらもない。日付の新しい2つなら、間隔の長さによらず成り立つ。圧縮したファイルには元の mtime を写す(6.2 節)。
      - ディレクトリの一覧は1機器で最大 1827 個なので軽い。
  - **止まっているかは Detchi が判定する。** 最後に書いてから、機器ごとに決まる時間(判定の時間)より空いた機器を `stale` とする。Koitohan の側で Detchi の設定を解釈しなくて済む。
    - 判定の時間は **`max(2 × I_min + T_max, 30s)`**。`I_min` はその機器の測定のうち、いちばん短い `interval`、`T_max` はいちばん長い `timeout`。既定の値(60s、1s)なら 121 秒。
      - ふだん書き込みの間がいちばん空くのは、間隔のいちばん短い測定で、前の回がすぐ応答し、次の回がタイムアウトしたときで、`I_min` にその測定の `timeout` を足した長さ。失敗も1行書くので、1回分が抜けることはない。余裕は Detchi の遅れ(Raspberry Pi の負荷、GC、ディスク)に備えるもの。
      - 下限の 30 秒は、`interval` がとても短い(1s など)ときに、少しの遅れで `stale` と判定しないため。動いているかを見るのが目的なので、30 秒ほど気づくのが遅れても困らない。
      - 判定の時間は設定の項目にしない。出力に `limit` として出すので、なぜ `stale` になったかは分かる。
      - 秒に満たない端は切り上げる(`interval` はミリ秒でも書けるため)。経過の秒数が、切り上げた `limit` より大きければ `stale`。出力の数と判定がいつも合う。
    - 起動の直後は `start` の行が書かれるので、測る時刻の分散(7.5 節)のせいで止まっていると判定されることはない。
    - 名前を一度も引けていない機器も、`status` が `error` の行を書く(7.6 節)ので、同じ判定でよい。
    - mtime と現在の時刻は、どちらも壁時計で比べる。
      - 時計が進む方に跳ぶと(RTC のない機械で chrony が時刻を合わせたときなど)、次に書かれるまでの1間隔だけ `stale` に見えることがある。次の行が書かれれば直るので、許容する。文書に書く。
      - 戻る方に跳んで mtime が未来になったときは、経過を 0 として `ok` にする。
    - `status` は、いま設定ファイルにあるものを読む。設定を変えて再起動していないと、足したばかりの機器は `never written` の `stale` になる。
      - 最新の `start` の行の `config_hash`(7.9 節)と比べれば「再起動待ち」と出せるが、ファイルを最後まで読むことになる。Koitohan では tmpfs の写し(9.1 節)を読むので、ずれは起きない。最初の版では入れず、案として残す。
  - 出力は、人が読む行を、設定にある機器ごとに1行、標準出力に出す。

    ```
    ok     core1  last 2026-10-24T01:23:45+09:00  age 12s    limit 121s
    stale  sw1    last 2026-10-24T01:05:02+09:00  age 1135s  limit 121s
    stale  sw2    never written                              limit 605s
    ```

    - 判定の語は `ok` と `stale` の2つだけ。記録の `status` と同じく英小文字にする。
    - 時刻はローカルの RFC 3339 で、秒まで。時間は秒の数に `s` を付ける(7.3 節の単位の書き方)。
    - **`-q`** で `stale` の行だけを出す。Koitohan の `bin/check_services.sh` は、その出力を NG の詳しい内容にそのまま使える(Koitohan の `-q` と同じ考え)。
    - 列は揃える。機器の名前の幅は、設定にある機器のうちいちばん長い名前に合わせる。`age` の幅も、設定にある機器すべてで揃える。`-q` でも同じ幅にして、出す行の組み合わせで幅が変わらないようにする。
    - 設定の誤りは標準エラー出力に出す。出し方は `check-config` と同じ(資格情報を出さない。7.1 節。最後に誤りの数の行も出す)。
    - 設定の警告も標準エラー出力に出す。標準出力は Koitohan が NG の詳しい内容にそのまま使うので混ぜない。警告だけなら終了コードには響かせない。
    - `<data_dir>` や機器のディレクトリがないときは、その機器を `never written` の `stale` にする。初めて起動する前の状態として、普通にありうるため。
    - 読めないとき(`eacces` など)は、理由を標準エラー出力に出し、その機器の行は出さない。ほかの機器の行はそのまま出し、終了コードは 1(判定できない)。
    - JSON は最初の版では出さない。使う側(Koitohan、`HEALTHCHECK`、cron)が見るのは終了コードで、細かく読みたければ記録そのものを読める。要望が出たら足す。
  - 終了コード

    | コード | 意味 |
    | --- | --- |
    | 0 | すべての機器が `ok`。 |
    | 1 | `stale` の機器がある。または判定できない(設定の誤り、`<data_dir>` が読めない)。 |
    | 2 | 使い方の誤り(知らない選択肢など)だけ。 |

    - 判定できないときも 1 にするのは、Docker の `HEALTHCHECK` が 0 を healthy、1 を unhealthy とし、2 を予約済み(使わない)としているため。設定が誤っていれば Detchi は動いていないはずなので、意味も合う。
  - 何も書かない。`<data_dir>` がなくても作らない。
  - BEAM をもう1つ起動するが、Raspberry Pi 5 でも 0.47 秒だった(3 節)。Koitohan のタイムアウト(要求1つに 20 秒)に十分に収まる。
    - メモリは約 60MB。ただし、`ulimit -n` が巨大な環境では、0.2.0 は約 2GB を取った(3 節の `+Q`)。
    - 頻繁に動かすと、Raspberry Pi には軽くない。Compose の例の間隔は 5 分にしている(8 節)。
  - 同じコマンドを `HEALTHCHECK` にも使える。リポジトリの `Dockerfile` には入れず(8 節)、入れるかは利用する側で判断する。

### 9.6 テスト

- Koitohan のスモークテストでは、問い合わせ先として snmpd のコンテナを立て、Detchi が記録することを確かめることになる。
- 資格情報がログに出ていないことも、Koitohan の側で確かめる(OpenLDAP の管理者のパスワードと同じ確認)。
- Detchi 自身のテストでは、SNMP の相手に OTP の `snmpa`(エージェント)をテストの中で立てる。snmpd が要らず、`noSuchObject`、`noSuchInstance`、`tooBig`、community の誤りを手元で起こせる(5 節。spike で確かめた)。`snmpa` とマネージャー(`snmpm`)は同じ VM で動く(2026-10-27 に確かめた)ので、テストのために別の VM を立てなくてよい。

### 9.7 Koitohan の側の参照先

[Koitohan](https://github.com/jolly-jive/Koitohan) の `docs/basic-design.md` のうち、Detchi に関わる節。

- 3.6 節:chrony。任意のサービスの前例。
- 7.8 節:NexPinger を利用者作業用コンテナに載せる案(保留)。
- 8 節:ネットワーク、接続元の制限、バックアップと復元、稼働の確認。

## 10. 未決定事項

- 記録したデータを使う別のプロジェクト(2 節)の名前、範囲、作り方。
  - 名前(Koitohan、Detchi と同じく、大阪の商家の住人から取るか)。
  - 提供する機能(整形、統計処理、可視化、チャート、警告のどこまでか)と形(CLI、ウェブ画面など)。
  - Koitohan に組み込むか、どう組み込むか。
- 設定ファイルの細部(7 節のたたき台の残り)。
  - YAML のエイリアス(`*switch` など)で使い回した測定の誤りは、アンカーの位置を指すので、同じ位置が `targets[1]` と `targets[2]` で2回出る。エイリアスの位置も示すには、`yamerl_constr` が返す木にはエイリアスの情報が残らないので、パーサーのトークンを見る別の作業が要る。
- RTT の精度(3.1 節)。最初の版は BEAM の単調な時計で測るので、Raspberry Pi が重いときは、受け取ってから Attempt が動くまでの遅れが RTT に乗る。気になるなら、カーネルの受信時刻(`SO_TIMESTAMPNS` の制御メッセージ)を使う。OTP の `socket` で取れるか、送った時刻とどう比べるかは未確認。
- プッシュ型の時刻の扱い(6.1 節。暫定の決め。実機で確かめて考え直す)。
- SNMP のインデックスと実体の対応が変わることへの対処。
  - 長期間記録すると、設定や構成の変更で、インデックス(`ifIndex` など)が指すインターフェースが変わることがある。そうなると、同じ OID の値が途中から別のインターフェースのものになる。
  - 起こる場面の例
    - 機器の再起動。RFC 2863 は、`ifIndex` を再初期化の前後で保つことを「できれば」としか求めていない。保つかどうかは機器の設定による(Cisco IOS の `snmp-server ifindex persist` など)。
    - モジュールの抜き差し。
    - 論理インターフェース(VLAN、ポートチャネル、トンネル)の作成と削除。
    - OS の更新。
  - 対処の案
    - 値と同じ要求に、`ifName`、`ifDescr`、`ifAlias` などの識別の OID を入れることを勧める(`sysUpTime.0` と同じ扱い。5 節)。Detchi は生の値を記録するだけで、対応付けは使う側に任せる。
      - これは採ることにした(2026-11-17)。利用者向けの文書(`docs/configuration.md`)で勧めている。Detchi の動きは変えていない。
    - (未検討)インデックスの表(たとえば `ifName` の列)を、ファイルの始めや一定の間隔で記録する。
    - (未検討)設定で、OID の数値ではなく名前(`ifName` の値など)でインターフェースを指定し、Detchi が引き直す。ただし、記録したものを解釈しないという方針(2 節、5 節)から外れる。
  - インターフェース以外の表(ENTITY-MIB の `entPhysicalIndex` など)にも同じ問題がある。
  - 参考:NMS 製品などの扱い(2026-10-23 に各製品の文書で確認)。大きく分けて、番号を名前で引き直すものと、識別の値も一緒に記録するものがある。
    - 番号を名前で引き直す
      - Zabbix(7.4)の動的インデックス:`<値の OID>["index","<インデックスの基の OID>","<探す文字列>"]` の形で、たとえば `ifDescr` の値が一致する行の番号を使う。表を walk してキャッシュし、以後は見つけた番号がまだ合っているかだけを確かめ、変わっていたら表を walk し直す([文書](https://www.zabbix.com/documentation/current/en/manual/config/items/itemtypes/snmp/dynamicindex))。
      - MRTG:対象の番号の代わりに、`#`(ifName)、`\`(ifDescr)、`!`(MAC アドレス)、`/`(IP アドレス)、`%`(ifType)で書ける。文書は ifName での指定を、スイッチのインターフェースを指す「唯一まともな方法」と呼んでいる。MAC アドレスの場合は、そのセッションの始めに番号を引くと書いてある([文書](https://oss.oetiker.ch/mrtg/doc/mrtg-reference.en.html))。
      - Cacti:データクエリーごとに再インデックスの方法を選ぶ。sysUpTime が戻ったとき(Uptime Goes Backwards)、インデックスの数が変わったとき(Index Count Changed)、すべての項目を確かめる(Verify All Fields)の3つ。行を見分ける項目は、一意で空でない列から Cacti が選ぶ(`index_order` で順を指定できる)([データクエリー](https://docs.cacti.net/Data-Queries.md)、[CLI](https://docs.cacti.net/Command-Line-Scripts.md))。
    - 番号で記録し、名前は付け足すだけ
      - Zabbix(7.4)の LLD:公式の汎用テンプレートは、項目のキーを `net.if.in[ifInOctets.{#SNMPINDEX}]` のように番号で作る。番号が変わると、古い項目は「もう見つからない」になり、設定に従って無効化、削除される。履歴は新しい番号の項目に分かれる([LLD](https://www.zabbix.com/documentation/current/en/manual/discovery/low_level_discovery)、[テンプレート](https://github.com/zabbix/zabbix/blob/release/7.4/templates/net/generic_snmp/README.md))。
      - Prometheus の snmp_exporter:既定の `if_mib` モジュールは、`ifIndex` から `ifAlias`、`ifDescr`、`ifName` を引いてラベルに足す。`ifIndex` のラベルは残すので、番号が変わると別の系列になる。`drop_source_indexes` で元の番号のラベルを外すこともできる([generator](https://github.com/prometheus/snmp_exporter/blob/main/generator/README.md))。
    - どの値で見分けるかを選ばせる
      - LibreNMS:ポートの関連付けの方法(port association mode)を `ifIndex`(既定)、`ifName`、`ifDescr`、`ifAlias` から機器ごとに選べる。全体の既定は `default_port_association_mode`。ただし公式の文書は見つからず、コミュニティの投稿と Issue による。選んだ値が機器に無いと、ポーリングのたびに新しいポートができる不具合の報告がある([フォーラム](https://community.librenms.org/t/port-association-mode/8518)、[Issue #17088](https://github.com/librenms/librenms/issues/17088))。
    - 名前も変わる機器がある(LibreNMS のフォーラムに、QNAP で ifName も変わった例)。どの方法も万能ではない。
