#!/bin/sh
# Seed only the disposable home created by workspace.sh.
set -eu
case "$1" in
    /private/tmp/swiftterm-check.????????) ;;
    *) exit 64 ;;
esac
cd "$1"
export HOME="$1" GIT_CONFIG_NOSYSTEM=1
mkdir Checks Logs Files
cat > .bashrc <<'EOF'
PS1='\[\e[1;36m\]\W\[\e[0m\] \[\e[32m\]❯\[\e[0m\] '
EOF
printf 'Review the changes\nRun the checks\n' > Files/tasks.txt
printf 'Notes\n' > Files/notes.md
printf 'name,status\nchecks,ready\n' > Files/status.csv
cat > Checks/check.sh <<'EOF'
#!/bin/sh
set -eu
log=../Logs/checks.log
if [ "${1:-}" != --quiet ]; then printf '\033[1;34mChecking files\033[0m\n\n'; fi
count=0
for file in ../Files/*; do
    test -s "$file"
    name=${file##*/}
    bytes=$(wc -c < "$file" | tr -d ' ')
    if [ "${1:-}" != --quiet ]; then
        printf '\033[32m✓\033[0m  %-16s %4s bytes\n' "$name" "$bytes"
    fi
    printf '%s  OK  %-14s %3s bytes\n' "$(date +%T)" "$name" "$bytes" >> "$log"
    count=$((count + 1))
done
printf '\033[1;32m%d checks passed\033[0m\n' "$count"
EOF
cd Checks
git init -q -b main --template=
git add check.sh
