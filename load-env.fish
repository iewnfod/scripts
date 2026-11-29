#!/usr/bin/env fish
# load-env.fish — fish 版: 把当前目录(或指定目录)下 .env / .env.local 中的变量 export 到当前终端
# .env.local 优先级高于 .env (同名变量会覆盖)
#
# 用法 (fish):
#   source load-env.fish            # 加载当前目录
#   source load-env.fish ~/myproj   # 加载指定目录
#
# 配套 bash/zsh 版: load-env.sh (两份实现功能一致, 语法互不兼容)

function __load_env:expand
    # 展开 $VAR / ${VAR} (未定义的变量替换为空, 与 bash 行为一致)
    # 手动重组字符串而非 eval, 因此值里的内容不会被 fish 执行
    set -l value $argv[1]
    set -l out ''
    while true
        # m[1]=整体 m[2]=前缀 m[3]={ 或空 m[4]=变量名 m[5]=剩余
        set -l m (string match -r -- '^([^$]*)\$(\{?)([A-Za-z_][A-Za-z0-9_]*)(.*)$' $value)
        test (count $m) -eq 0; and break
        set out $out$m[2]
        if set -q $m[4]
            set out $out$$m[4]
        end
        set value $m[5]
        # 只有 ${VAR} 形式才吃掉紧随其后的 }
        if test -n "$m[3]"; and string match -q -- '}*' $value
            set value (string replace -- '}' '' $value)
        end
    end
    printf '%s' $out$value
end

function __load_env:file
    # 逐行解析并导出单个文件; fish 没有子 shell 问题, set -gx 直接作用于当前终端
    set -l file $argv[1]
    set -l count 0
    while read -l line; or test -n "$line"
        set line (string trim -- $line)

        # 跳过空行和注释行
        test -z "$line"; and continue
        string match -q -- '#*' $line; and continue

        # 去掉可选的 export 前缀
        set line (string replace -r -- '^export[[:space:]]+' '' $line)

        if not string match -q -- '*=*' $line
            echo "load-env: 忽略无法解析的行: $line" >&2
            continue
        end

        set -l kv (string split -m 1 -- '=' $line)
        set -l key (string trim -- $kv[1])
        set -l value $kv[2]

        # 变量名必须是合法标识符
        if not string match -qr -- '^[A-Za-z_][A-Za-z0-9_]*$' $key
            echo "load-env: 忽略非法变量名: $key" >&2
            continue
        end

        if string match -q -- '"*' $value
            # 双引号: 取到结束引号为止, 值内允许 $var 展开
            set value (string match -r -- '^"([^"]*)' $value)[2]
            set value (__load_env:expand $value)
        else if string match -q -- "'*" $value
            # 单引号: 原样保留, 不做任何展开
            set value (string match -r -- "^'([^']*)" $value)[2]
        else
            # 无引号: 去掉行内注释 (# 前须有空白) 及首尾空白, 值内允许 $var 展开
            set value (string replace -r -- '[[:space:]]#.*$' '' $value)
            set value (string trim -- $value)
            set value (__load_env:expand $value)
        end

        set -gx $key $value
        set count (math $count + 1)
    end < $file
    echo "load-env: 已从 "(basename $file)" 加载 $count 个变量"
end

function __load_env:main
    set -l dir $PWD
    if set -q argv[1]
        set dir $argv[1]
    end

    set -l found 0
    for f in $dir/.env $dir/.env.local
        if test -f $f
            __load_env:file $f
            set found 1
        end
    end

    if test $found -eq 0
        echo "load-env: 未找到 $dir/.env 或 .env.local, 什么都没加载" >&2
        functions -e __load_env:expand __load_env:file __load_env:main
        return 1
    end

    # 清理辅助函数; set -l 的临时变量随块结束自动回收
    functions -e __load_env:expand __load_env:file __load_env:main
end

__load_env:main $argv
