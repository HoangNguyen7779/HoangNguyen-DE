"""Logger 2 kênh (console + file) dùng chung cho pipeline."""
from __future__ import annotations

import logging
import sys

from src.config import SETTINGS

LOG_FORMAT = "%(asctime)s | %(levelname)s | %(name)s | %(message)s"


def get_logger(name: str = "pipeline") -> logging.Logger:
    logger = logging.getLogger(name)
    # Gọi nhiều lần không gắn thêm handler -> không bị in log lặp.
    if logger.handlers:
        return logger

    # Neo theo gốc repo thay vì Path("logs") tương đối với thư mục đang đứng,
    # để chạy script từ đâu thì log cũng vào đúng <repo>/logs/pipeline.log.
    log_dir = SETTINGS.log_dir
    log_dir.mkdir(parents=True, exist_ok=True)

    logger.setLevel(logging.INFO)
    formatter = logging.Formatter(LOG_FORMAT)

    file_handler = logging.FileHandler(log_dir / "pipeline.log", encoding="utf-8")
    file_handler.setLevel(logging.INFO)
    file_handler.setFormatter(formatter)

    stream_handler = logging.StreamHandler(sys.stdout)
    stream_handler.setLevel(logging.INFO)
    stream_handler.setFormatter(formatter)

    logger.addHandler(file_handler)
    logger.addHandler(stream_handler)
    logger.propagate = False
    return logger
