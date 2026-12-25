#!/bin/zsh
set -e
cd -- "$(dirname -- "$0")"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# 起動のたびに GitHub の main から最新を取り込む。
# 早送りで済む場合だけ更新し、手元の変更を消したり上書きしたりはしない。
# 更新できないときは理由を表示して、今ある内容のまま起動する。
deps_changed=0

find_git() {
  local g
  for g in /opt/homebrew/bin/git /usr/local/bin/git; do
    if [[ -x $g ]]; then print -r -- $g; return 0; fi
  done
  # /usr/bin/git は開発ツール未導入だとインストールの画面を出すため、導入済みのときだけ使う
  if [[ -x /usr/bin/git ]] && /usr/bin/xcode-select -p >/dev/null 2>&1; then
    print -r -- /usr/bin/git; return 0
  fi
  g='/Applications/GitHub Desktop.app/Contents/Resources/app/git/bin/git'
  if [[ -x $g ]]; then print -r -- $g; return 0; fi
  return 1
}

update_from_github() {
  local git_cmd branch remote merge_ref rbranch before after changed
  if ! git_cmd=$(find_git); then
    print '更新をスキップしました：git が見つかりません。今ある内容で起動します。'
    return 0
  fi
  if ! "$git_cmd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    print '更新をスキップしました：このフォルダは GitHub と結びついていません。今ある内容で起動します。'
    return 0
  fi

  branch=$("$git_cmd" symbolic-ref --quiet --short HEAD 2>/dev/null || true)
  if [[ $branch != main ]]; then
    print "更新をスキップしました：main ではなく「${branch:-特定のコミット}」を開いています。今ある内容で起動します。"
    return 0
  fi

  remote=$("$git_cmd" config --get branch.main.remote 2>/dev/null || true)
  merge_ref=$("$git_cmd" config --get branch.main.merge 2>/dev/null || true)
  rbranch=${merge_ref#refs/heads/}
  [[ -n $rbranch ]] || rbranch=main
  if [[ -z $remote ]]; then
    if "$git_cmd" remote get-url origin >/dev/null 2>&1; then
      remote=origin
    else
      remote=$("$git_cmd" remote 2>/dev/null | head -n 1)
    fi
  fi
  if [[ -z $remote ]]; then
    print '更新をスキップしました：GitHub の取得先が設定されていません。今ある内容で起動します。'
    return 0
  fi

  print 'GitHub から最新を確認しています…'
  # パスワード入力などで止まらないようにする
  export GIT_TERMINAL_PROMPT=0
  [[ -n $GIT_SSH_COMMAND ]] || export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=10'
  if ! "$git_cmd" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=15 \
      fetch --quiet "$remote" "$rbranch" >/dev/null 2>&1; then
    print '更新をスキップしました：GitHub につながりませんでした（ネット接続を確認してください）。今ある内容で起動します。'
    return 0
  fi

  before=$("$git_cmd" rev-parse HEAD)
  if ! "$git_cmd" merge --ff-only --quiet FETCH_HEAD >/dev/null 2>&1; then
    if [[ -n $("$git_cmd" status --porcelain 2>/dev/null) ]]; then
      print '更新をスキップしました：このフォルダに手元で変えたファイルがあり、最新と重なります。手元の変更はそのまま残しています。今ある内容で起動します。'
    else
      print '更新をスキップしました：手元の main と GitHub の main が別々に進んでいます。手元の内容はそのまま残しています。今ある内容で起動します。'
    fi
    return 0
  fi
  after=$("$git_cmd" rev-parse HEAD)

  if [[ $before == $after ]]; then
    print '最新の状態です。'
    return 0
  fi
  print '最新の内容に更新しました。'
  changed=$("$git_cmd" diff --name-only "$before" "$after" -- package.json package-lock.json)
  [[ -z $changed ]] || deps_changed=1
  return 0
}

update_from_github

install_deps() {
  print '必要な部品を準備しています（npm install）…'
  if ! npm install --no-audit --no-fund; then
    print '部品の準備に失敗しました。ネット接続を確認して、もう一度開いてください。'
    read '?Enter で閉じます。'
    exit 1
  fi
}

if curl --fail --silent --max-time 2 http://127.0.0.1:5173/ | /usr/bin/grep -q '<title>舞台用語ライブラリ</title>'; then
  if (( deps_changed )) && command -v npm >/dev/null 2>&1; then
    install_deps
    print '部品が変わりました。すでに開いているターミナルで Control + C を押して止め、もう一度この起動.commandを開いてください。'
  fi
  open http://127.0.0.1:5173/
  exit 0
fi

if ! command -v npm >/dev/null 2>&1; then
  print 'Node.js が見つかりません。Node.js を準備してから開いてください。'
  read '?Enter で閉じます。'
  exit 1
fi

if (( deps_changed )) || [[ ! -d node_modules ]]; then
  install_deps
fi

npm run dev -- --open
