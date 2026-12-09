# redmine_personal_kanban

各ユーザーが「実際にやる順番」でチケットを並べる、個人のフローのための Redmine カンバンプラグイン。

## 開発環境

OrbStack（または Docker）と Docker Compose が必要です。

```sh
make up        # Redmine 5.1 を http://localhost:3051、6.x を http://127.0.0.1:3061 で起動する
make test      # プラグインのテストを 5.1 と 6.x の両方で実行する（5.1 が失敗しても 6.x を実行するには make -k test）
make lint      # RuboCop を実行する
make help      # コマンドの一覧
```

- 開発用の管理者は `admin` / `admin1234` です。
- 2つの版を同じホスト名で開くと、ポートが違ってもセッション Cookie が共有され、片方を開くともう片方のログインが外れます。上の例のように `localhost` と `127.0.0.1` で開き分けてください。
