"""Demonstração: duas sessões simultâneas tentam reservar o mesmo horário.

Roda dois cenários com duas conexões reais ao banco (sessão A e sessão B,
ambas como app_reservas) e imprime a linha do tempo:

  Cenário 1: A reserva e ainda não confirmou; B tenta o mesmo horário e
             FICA ESPERANDO; A dá COMMIT; B recebe o erro de conflito.
  Cenário 2: igual, mas A desiste (ROLLBACK); B consegue reservar.

No fim, desfaz as reservas criadas pela demonstração.
Uso: uv run python scripts/demo_concorrencia.py
"""

from __future__ import annotations

import os
import threading
import time
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import psycopg

FUSO = ZoneInfo("America/Fortaleza")
APP = os.environ.get("APP_URL", "postgresql://app_reservas:app_dev_123@127.0.0.1:55432/reservas")
OWNER = os.environ.get("OWNER_URL", "postgresql://reservas_owner:owner_dev_123@127.0.0.1:55432/reservas")
DIA = date.today() + timedelta(days=45)
SALA = "LAB-03"
T0 = time.monotonic()


def log(sessao: str, msg: str) -> None:
    print(f"[t={time.monotonic() - T0:5.2f}s] {sessao}: {msg}", flush=True)


def h(hora: int) -> datetime:
    return datetime(DIA.year, DIA.month, DIA.day, hora, tzinfo=FUSO)


SQL = "SELECT criar_reserva(%s, %s, %s, %s, %s, %s)"


def sessao_b(usuario: int, ini: int, fim: int, criadas: list[int]) -> None:
    with psycopg.connect(APP) as b:
        pid = b.execute("SELECT pg_backend_pid()").fetchone()[0]
        log("B", f"(pid {pid}) BEGIN; SELECT criar_reserva(... {SALA} {ini}h–{fim}h ...)  -> aguardando...")
        try:
            rid = b.execute(SQL, (usuario, SALA, h(ini), h(fim), 5, "Sessão B")).fetchone()[0]
            b.commit()
            criadas.append(rid)
            log("B", f"COMMIT ok — reserva {rid} criada")
        except psycopg.Error as e:
            log("B", f"ERRO [{e.sqlstate}] {e.diag.message_primary}")


def cenario(titulo: str, desfecho_a: str, criadas: list[int]) -> None:
    print(f"\n=== {titulo} ===")
    with psycopg.connect(APP) as a:
        pid = a.execute("SELECT pg_backend_pid()").fetchone()[0]
        log("A", f"(pid {pid}) BEGIN; SELECT criar_reserva(3, '{SALA}', {DIA} 08h, 10h, ...)")
        rid = a.execute(SQL, (3, SALA, h(8), h(10), 5, "Sessão A")).fetchone()[0]
        log("A", f"reserva {rid} inserida, transação AINDA ABERTA")

        t = threading.Thread(target=sessao_b, args=(2, 9, 11, criadas))
        t.start()
        time.sleep(2)

        with psycopg.connect(OWNER) as o:
            espera = o.execute(
                "SELECT pid, locktype, mode FROM pg_locks WHERE NOT granted").fetchall()
        log("--", f"pg_locks: pedidos de lock NÃO concedidos (pid, tipo, modo) = {espera}")

        if desfecho_a == "commit":
            a.commit()
            criadas.append(rid)
            log("A", "COMMIT")
        else:
            a.rollback()
            log("A", "ROLLBACK (desistiu)")
        t.join()


def main() -> None:
    criadas: list[int] = []
    try:
        cenario("Cenário 1: A confirma, B é recusada", "commit", criadas)
        # limpa para o cenário 2 começar do mesmo estado
        with psycopg.connect(OWNER) as o:
            o.execute("DELETE FROM reserva WHERE id = ANY(%s)", (criadas,))
        cenario("Cenário 2: A desiste, B consegue", "rollback", criadas)
    finally:
        with psycopg.connect(OWNER) as o:
            o.execute("DELETE FROM reserva WHERE id = ANY(%s)", (criadas,))
            o.execute("DELETE FROM log_reserva WHERE reserva_id = ANY(%s)", (criadas,))
        print("\n(reservas da demonstração removidas)")


if __name__ == "__main__":
    main()
