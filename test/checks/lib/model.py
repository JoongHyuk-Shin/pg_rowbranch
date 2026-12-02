from dataclasses import dataclass, field

ABSENT = object()


class BranchError(Exception):
    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


@dataclass
class Branch:
    rows: dict[int, str]
    parent: str | None
    base: dict[int, str] = field(default_factory=dict)


class Model:
    def __init__(self) -> None:
        self.branches: dict[str, Branch] = {"main": Branch(rows={}, parent=None)}

    def create_branch(self, name: str, source: str = "main") -> None:
        if source not in self.branches:
            raise BranchError("RB404")
        if name in self.branches:
            raise BranchError("RB400")
        snapshot = dict(self.branches[source].rows)
        self.branches[name] = Branch(rows=snapshot, parent=source, base=dict(snapshot))

    def drop_branch(self, name: str) -> None:
        if name == "main":
            raise BranchError("RB400")
        if name not in self.branches:
            raise BranchError("RB404")
        if any(branch.parent == name for branch in self.branches.values()):
            raise BranchError("RB400")
        del self.branches[name]

    def insert(self, branch: str, key: int, value: str) -> None:
        rows = self.rows_of(branch)
        if key in rows:
            raise BranchError("23505")
        rows[key] = value

    def update(self, branch: str, key: int, value: str) -> None:
        rows = self.rows_of(branch)
        if key in rows:
            rows[key] = value

    def delete(self, branch: str, key: int) -> None:
        self.rows_of(branch).pop(key, None)

    def merge(self, name: str) -> int:
        if name not in self.branches:
            raise BranchError("RB404")
        source = self.branches[name]
        if source.parent is None:
            raise BranchError("RB400")
        target = self.branches[source.parent]
        keys = set(source.rows) | set(target.rows) | set(source.base)
        for key in keys:
            base, mine, theirs = source.base.get(key, ABSENT), source.rows.get(key, ABSENT), target.rows.get(key, ABSENT)
            if mine != base and theirs != base and mine != theirs:
                raise BranchError("RB409")
        applied = 0
        for key in keys:
            base, mine = source.base.get(key, ABSENT), source.rows.get(key, ABSENT)
            if mine == base:
                continue
            applied += 1
            if mine is ABSENT:
                target.rows.pop(key, None)
            else:
                target.rows[key] = mine
        source.rows = dict(target.rows)
        source.base = dict(target.rows)
        return applied

    def diff(self, name: str) -> list[tuple[int, str, str | None, str | None]]:
        if name not in self.branches:
            raise BranchError("RB404")
        branch = self.branches[name]
        changes = []
        for key in sorted(set(branch.rows) | set(branch.base)):
            base, mine = branch.base.get(key, ABSENT), branch.rows.get(key, ABSENT)
            if mine == base:
                continue
            op = "insert" if base is ABSENT else "delete" if mine is ABSENT else "update"
            changes.append((key, op, None if base is ABSENT else base, None if mine is ABSENT else mine))
        return changes

    def rows_of(self, branch: str) -> dict[int, str]:
        if branch not in self.branches:
            raise BranchError("RB404")
        return self.branches[branch].rows

    def contents(self, branch: str) -> list[tuple[int, str]]:
        return sorted(self.rows_of(branch).items())
