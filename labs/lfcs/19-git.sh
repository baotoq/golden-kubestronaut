DOMAIN=essential MINUTES=7 HOST=srv1
TITLE="Git: nhánh, merge, sửa xung đột, bỏ commit"
DOC=https://git-scm.com/docs
read -rd '' TASK <<'EOF'
On srv1 in the repository /root/app (branch main):

1. Merge the branch feature into main. There is a conflict in config.ini: keep port=9090 (from feature) and debug=false (from main).
2. The commit with the message "Add secret" on main must be undone with a new commit. Do not rewrite the history.
3. The file build.log must stay on disk, but Git must not track it any more, and must ignore all .log files.
4. Tag the final commit of main as v1.0 (annotated) and push main and the tag to the remote origin.
EOF
read -rd '' HINT <<'EOF'
Hoàn tác bằng commit mới: `git revert`. Bỏ theo dõi mà giữ file: `git rm --cached`. Tag có chú thích: `git tag -a`.
EOF
read -rd '' WHY <<'EOF'
`git revert` an toàn với nhánh đã chia sẻ. `git reset` viết lại lịch sử, người khác pull sẽ rối.
Thêm vào .gitignore không có tác dụng với file đã được theo dõi, nên phải `git rm --cached` trước. `git push` không tự đẩy tag.
EOF
setup() { reset_vms; run_on srv1 <<'E'
git config --global user.name lab; git config --global user.email lab@example.com; git config --global init.defaultBranch main
rm -rf /root/app /srv/app.git; git init -q --bare /srv/app.git; git init -q /root/app; cd /root/app; git remote add origin /srv/app.git
printf 'port=8080\ndebug=true\n' >config.ini; echo log >build.log; git add .; git commit -qm "Initial"
git switch -qc feature; printf 'port=9090\ndebug=true\n' >config.ini; echo f >feature.txt; git add .; git commit -qm "New port"
git switch -q main; printf 'port=8080\ndebug=false\n' >config.ini; git commit -qam "Debug off"
echo "password=123" >secret.txt; git add .; git commit -qm "Add secret"; echo readme >README; git add .; git commit -qm "Add readme"; git push -q origin main
E
}
solve() {
cd /root/app
git merge feature || true
printf 'port=9090\ndebug=false\n' > config.ini
git add config.ini
git commit -m "Merge feature"
git revert --no-edit $(git log --format=%h --grep '^Add secret$')
echo '*.log' >> .gitignore
git rm --cached build.log
git add .gitignore
git commit -m "Ignore log files"
git tag -a v1.0 -m "Version 1.0"
git push origin main v1.0
}
check() {
  s1 "feature đã merge vào main" 'cd /root/app && git merge-base --is-ancestor feature main && test -f feature.txt'
  s1 "config.ini đúng, hết xung đột" 'cd /root/app && [ "$(git show main:config.ini | sort | xargs)" = "debug=false port=9090" ]'
  s1 "secret.txt đã bị bỏ bằng commit mới" 'cd /root/app && ! git cat-file -e main:secret.txt && git log --format=%s main | grep -qx "Add secret"'
  s1 "build.log còn trên đĩa, Git bỏ qua" 'cd /root/app && test -f build.log && ! git ls-files | grep -q build.log && git check-ignore -q build.log && git check-ignore -q other.log'
  s1 "Tag v1.0 có chú thích, trỏ vào main" 'cd /root/app && [ "$(git cat-file -t v1.0)" = tag ] && [ "$(git rev-parse v1.0^{commit})" = "$(git rev-parse main)" ]'
  s1 "Đã push main và tag" '[ "$(git -C /srv/app.git rev-parse main)" = "$(git -C /root/app rev-parse main)" ] && git -C /srv/app.git rev-parse v1.0'
}
