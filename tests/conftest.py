"""Fixtures dos testes. Cada teste roda numa transação desfeita ao final
(ROLLBACK), então o banco volta ao estado da carga."""

from __future__ import annotations

import os
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import psycopg
import pytest

FUSO = ZoneInfo("America/Fortaleza")
PORTA = os.environ.get("PGPORT", "55432")
OWNER_DSN = os.environ.get("OWNER_URL", f"postgresql://reservas_owner:owner_dev_123@127.0.0.1:{PORTA}/reservas")
APP_DSN = os.environ.get("APP_URL", f"postgresql://app_reservas:app_dev_123@127.0.0.1:{PORTA}/reservas")

# Dia distante, sem reservas da carga (a carga vai até ~15 dias à frente).
DIA_LIVRE = date.today() + timedelta(days=60)


def quando(hora: str, dia: date = DIA_LIVRE) -> datetime:
    h, m = map(int, hora.split(":"))
    return datetime(dia.year, dia.month, dia.day, h, m, tzinfo=FUSO)


@pytest.fixture
def owner():
    conn = psycopg.connect(OWNER_DSN)
    yield conn
    conn.rollback()
    conn.close()


@pytest.fixture
def app():
    conn = psycopg.connect(APP_DSN)
    yield conn
    conn.rollback()
    conn.close()


@pytest.fixture
def novo_usuario(owner):
    """Usuário sem reservas, criado dentro da transação do teste."""
    def _criar(tipo: str = "ALUNO", ativo: bool = True) -> int:
        n = owner.execute("SELECT coalesce(max(id), 0) + 1 FROM usuario").fetchone()[0]
        (uid,) = owner.execute(
            "INSERT INTO usuario (nome, email, matricula, tipo, ativo) "
            "VALUES (%s, %s, %s, %s, %s) RETURNING id",
            (f"Teste {n}", f"teste{n}@reservas.edu.br", f"T{n:07d}", tipo, ativo),
        ).fetchone()
        return uid
    return _criar


def criar(conn, usuario, sala, inicio, fim, pessoas=5, finalidade="Teste"):
    return conn.execute(
        "SELECT criar_reserva(%s, %s, %s, %s, %s, %s)",
        (usuario, sala, inicio, fim, pessoas, finalidade),
    ).fetchone()[0]
