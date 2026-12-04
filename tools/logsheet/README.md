# 記録を Google スプレッドシートに送る（受け口の作り方）

時計のアプリの記録の頁で MENU（UP の長押し）→「Send」を選ぶと、まだ送っていない記録が
スマホの Garmin Connect アプリを通して、ここで作る受け口に送られ、スプレッドシートの
「log」という表に 1 件 1 行で入る。

## 1. 受け口を作る（1 回だけ）

1. Google ドライブで新しいスプレッドシートを作る（名前は何でもよい）。
2. メニューの「拡張機能」→「Apps Script」を開く。
3. 最初からある `Code.gs` の中身を全部消して、このフォルダーの `Code.gs` の中身を貼り付けて保存する。
4. 左の歯車（プロジェクトの設定）→ いちばん下の「スクリプト プロパティ」→「スクリプト プロパティを追加」。
   - プロパティ：`TOKEN`
   - 値：自分で決めた合言葉（英数字 20 文字くらい。時計の側にも同じものを入れる）
5. 右上の「デプロイ」→「新しいデプロイ」→ 種類の歯車で「ウェブアプリ」を選ぶ。
   - 次のユーザーとして実行：自分
   - アクセスできるユーザー：全員
6. 「デプロイ」を押す。初回は Google アカウントへのアクセスの許可を求められるので、自分のアカウントで許可する。
7. 出てきた「ウェブアプリ」の URL（`https://script.google.com/macros/s/…/exec`）を控える。

## 2. 時計のアプリに URL と合言葉を入れてビルドする

URL と合言葉は Git に入れない。`build/`（Git の管理外）に置く。

`build/endpoint/properties.xml`:

```xml
<resources>
    <properties>
        <property id="logUrl" type="string">https://script.google.com/macros/s/…/exec</property>
        <property id="logToken" type="string">決めた合言葉</property>
    </properties>
</resources>
```

`build/endpoint.jungle`:

```
base.resourcePath = $(base.resourcePath);../build/endpoint
```

ビルド（`app` フォルダーで）:

```
monkeyc -f "monkey.jungle;../build/endpoint.jungle" -d instinct2x -o ../bin/GridApp.prg -y %USERPROFILE%\.garmin\developer_key.der -l 3
```

`endpoint.jungle` を付けずにビルドしたアプリでは、Send を選ぶと「no URL set」と出る。

## 3. 送る

- スマホの Garmin Connect アプリが時計とつながっていて、スマホがネットにつながっていること。
- 記録の頁で MENU →「Send」。2 行目に「sending 12」→「all sent」と出れば完了。
- 失敗すると「error 数字」と出る。主な数字:
  - `-104`：スマホとつながっていない
  - `-300`：時間切れ
  - `-1001`：https でない URL
  - `200 token`：合言葉が違う
- 送った記録は時計からは消えない（「Clear log」で消す）。同じ記録を 2 回送っても、表には 1 回しか入らない。

## 表の列

日時 / 種類（JCC/JCG・SOTA・POTA）/ 番号 / 記録の ID / 通し番号

- 記録の ID は、時計にアプリを入れ直すと変わる（通し番号も 0 からやり直しになるため、ID で区別する）。

## 手元で試す（シミュレーター）

`python tools/logsheet/mock_server.py 8765 test` で、同じ決まりで答える受け口が手元に立つ。
ただしシミュレーターは http の URL を `-1001` で断ることがある。
