
# 🚀 CLONE_GITLAB_SUBGROUP

Automate cloning all repositories (and subgroups) from a GitLab subgroup, with support for submodules and folder structure mirroring.

---

## 📂 Contents

- [`clone-gitlab-subgroup.sh`](clone-gitlab-subgroup.sh) — Main Bash script for discovering and cloning repositories.

---

## 📝 What Does This Script Do?

- **Discovers** all repositories in a GitLab subgroup (optionally including all subgroups).
- **Clones** each repository, including submodules.
- **Mirrors** the GitLab folder structure locally (optional).
- **Skips** already cloned or archived repositories (configurable).
- **Shows** a tree view of the structure (dry-run mode).

---

## ⚡️ Quick Start

1. **Set up your variables**  
   Open the script and edit these at the top:
   - `GITLAB_TOKEN` — Your GitLab personal access token.
   - `GROUP` — The full path after `gitlab.com/`, e.g. `ORG/GROUP/SUBGROUP`.
   - `DEST` — Local directory for cloned repositories.

2. **Make the script executable**
   ```sh
   chmod +x clone-gitlab-subgroup.sh
   ```

3. **Run the script**
   ```sh
   ./clone-gitlab-subgroup.sh
   ```

---

## ⚙️ Configuration Options

- `INCLUDE_SUBGROUPS` — `true` to include all subgroups recursively.
- `MAINTAIN_STRUCTURE` — `true` to mirror GitLab’s folder structure.
- `SKIP_ARCHIVED` — `true` to skip archived repositories.
- `TREE_VIEW_ONLY` — `true` for a dry-run tree view (no cloning).

---

## 🛠️ Dependencies

- `curl`
- `jq`
- `git` (unless using tree view only)

---

## 💡 Example

```sh
./clone-gitlab-subgroup.sh
```

---

## 🧐 Notes

- **Token scopes needed:** `read_repository`, `read_api`
- **Group path example:**  
  For `https://gitlab.com/org/mygroup/subgroup`, use  
  `GROUP="org/mygroup/subgroup"`
- **Tree view mode:**  
  Set `TREE_VIEW_ONLY=true` to preview the structure without cloning.

---

## 📖 More Info

See comments in [`clone-gitlab-subgroup.sh`](clone-gitlab-subgroup.sh) for advanced usage and troubleshooting.

---