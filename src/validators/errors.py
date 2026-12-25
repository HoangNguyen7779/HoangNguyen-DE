"""Gom error_code theo từng dòng: một dòng có thể vi phạm nhiều rule, nối bằng '|'."""
from __future__ import annotations

import pandas as pd

SEPARATOR = "|"


class RowErrors:
    def __init__(self, df: pd.DataFrame):
        self.df = df
        self.codes: list[list[str]] = [[] for _ in range(len(df))]

    def add(self, mask: pd.Series, code: str) -> None:
        # Theo vị trí chứ không theo index: index của df đầu vào có thể trùng.
        for i, bad in enumerate(mask.fillna(False).astype(bool).tolist()):
            if bad and code not in self.codes[i]:
                self.codes[i].append(code)

    def merge(self, other: "RowErrors") -> "RowErrors":
        for mine, theirs in zip(self.codes, other.codes, strict=True):
            mine.extend(c for c in theirs if c not in mine)
        return self

    def rejected(self) -> list[bool]:
        return [bool(c) for c in self.codes]

    def split(self) -> tuple[pd.DataFrame, pd.DataFrame]:
        """(valid, reject); reject có thêm cột error_code. Không sửa df đầu vào."""
        bad = pd.Series(self.rejected(), index=self.df.index, dtype=bool)
        reject = self.df[bad].copy()
        reject["error_code"] = [SEPARATOR.join(c) for c in self.codes if c]
        return self.df[~bad].copy(), reject
