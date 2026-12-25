# <img src="docs/images/detchi.svg" alt="Detchi のアイコン" width="48" align="absmiddle"> Detchi

[English](README.md) | 日本語

ネットワークのメトリックス(ICMP / TCP / UDP の RTT と、SNMP の値)を、収集して記録するだけのサービスです。Linux の上で動き続けてネットワーク機器を測り、測ったものを JSON Lines のファイルに書きます。

警告、チャート、統計の計算はしません。記録をダウンロードして、別の仕組みで行ってください。

Elixir/OTP で書いています。[Koitohan](https://github.com/jolly-jive/Koitohan)(Raspberry Pi で動く、ネットワーク機器向けの小さな管理サーバ)に組み込むために作っていますが、Koitohan には依存しません。

*最新のリリースは [v0.2.3](https://github.com/jolly-jive/Detchi/releases/tag/v0.2.3) です。*

## 名前

「でっち(丁稚)」。大阪の商家の丁稚です。Koitohan は商家の末娘(「小いとはん」)から取った名前なので、同じ商家の住人として並べました。丁稚奉公は厳しいものでしたが、手代、番頭、暖簾分けへと続く、商人としての修行の場でもありました。いまは RTT と SNMP を書き留めるだけですが、gNMI や NETCONF を覚えて育っていく余地があります。

## 機能(現時点)

- ICMP Echo、TCP の接続、UDP(DNS、NTP、QUIC)の RTT。
- SNMP の get。v2c と v3(noAuthNoPriv、authNoPriv、authPriv。MD5、SHA-1、SHA-2、DES、AES-128)。
- 設定ファイルは YAML で1つだけ。厳しく検査します。知らないキー、重なったキー、型の誤りがあれば、起動のときに行と桁を示して止まります。
- 資格情報は、記録、エラーのメッセージ、ログのどこにも出しません。
- 測る時刻は、名前から決まる位相で間隔の中に散らばり、再起動しても変わりません。
- ホスト名は一定の間隔で引き直します。引き直しに失敗したら、前のアドレスで測り続けます。
- 記録のファイルは機器ごと、日ごと(`TZ` によるローカルの日付)。日が終わったら gzip か zstd で圧縮し、`retention_days` を過ぎたら消します。
- `start` と `stop` の行、機器ごとの設定のフィンガープリント、壁時計(wall clock)が跳んだことを示す行を書くので、記録の欠けや設定の変化を記録から読めます。

## 動かすのに要るもの

- Linux。
- Erlang/OTP 28 以上(zstd に OTP 28 が要ります)。escript は ERTS を含みません。
- ビルドには Elixir 1.19 以上。
- `flock` コマンド。util-linux か BusyBox のもの(イメージには入っています)。
- ICMP には、`net.ipv4.ping_group_range` が動かすユーザーのグループを含むこと(権限の要らない ICMP のソケットを使います)。Docker の既定の値で動きます。

## ビルドと実行

```sh
mix deps.get
MIX_ENV=prod mix escript.build   # ./detchi ができる
```

```sh
./detchi check-config            # 設定ファイルを検査する
./detchi run                     # サービスとして動かす
./detchi status                  # 機器ごとに記録が書かれ続けているか確かめる
```

コンテナで動かすこともできます。リリースは Docker Hub に `cayenneryo/detchi` として公開しています(amd64、arm64)。イメージを自分でビルドすることもできます。

```sh
docker build -t detchi .
```

Compose の例と要る設定は、[運用](docs/operation.ja.md#コンテナで動かす)にあります。

設定ファイルは `$DETCHI_CONFIG`、なければ `/etc/detchi/detchi.yml` です。短い例:

```yaml
data_dir: /var/lib/detchi
compression: gzip

credentials:
  campus-v2c: { version: v2c, community: "..." }

targets:
  - name: core1
    host: 192.0.2.1
    snmp:
      credential: campus-v2c
    probes:
      - { name: ping, protocol: icmp }
      - { name: ssh,  protocol: tcp, port: 22 }
      - { name: sysuptime, protocol: snmp, interval: 300s, oids: ["1.3.6.1.2.1.1.3.0"] }
```

設定を変えたら、Detchi を再起動してください。SIGHUP では読み直しません。

## 文書

- [設定](docs/configuration.ja.md):設定ファイルのすべてのキー、既定値、検査の内容。
- [記録](docs/records.ja.md):記録のファイルと行の形、結果の意味、読み方。
- [運用](docs/operation.ja.md):ビルド、起動と停止、ログ、コンテナ、クラッシュダンプ。
- [基本設計書](docs/basic-design.md)(日本語だけ):設計の背景、決まったこと、未決定事項。

## 記事

Detchi と [NexPinger](https://github.com/jolly-jive/nexpinger) について、Qiita に2本の記事を書きました。

- [ネットワーク屋が Claude Code と Elixir/OTP で、機器更新の根拠になる「長期記録」の仕組みを作っている話](https://qiita.com/CayenneRyo/items/08ccbfa6a6fcae7cf8bb)(Elixir Advent Calendar 2026、20 日目):Claude Code での作り方。
- [Zabbix と並べて使う、ネットワーク機器の長期記録 Detchi と今を深掘りする NexPinger](https://qiita.com/CayenneRyo/items/88d6c5f391e16084e727)(Zabbix Advent Calendar 2026、23 日目):何のための道具か、Zabbix と並べた使い方。

## Koitohan

[Koitohan](https://github.com/jolly-jive/Koitohan) は、同じ作者のネットワーク機器向けの小さな管理サーバです。Detchi は汎用のサービスとして作り、Koitohan に固有のことは Koitohan の側で足します。

## ライセンス

Copyright 2026 Cayenne Ryo

[Apache License 2.0](LICENSE) で公開しています。[NOTICE](NOTICE) も参照してください。

## アイスクリーム

Detchi が役に立ったら、アイスクリームを奢ってください。🍦

*これはお願いであって、ライセンスの条件ではありません。Detchi は Apache-2.0 で、追加の条件はありません。*
