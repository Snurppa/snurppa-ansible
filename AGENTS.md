# Agent rules

Config changes go in the repo (role tasks, `files/`, templates). Then give the user the scoped playbook command:

```bash
ansible-playbook main.yml --tags nvim --skip-tags sudo
```

Never give ad-hoc shell commands that change the machine directly (`brew install`, headless nvim, editing files under `~`). They drift from the repo and are lost on a fresh provision.

If a needed step has no role task, add the task first, then give the command.
