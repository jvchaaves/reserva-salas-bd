"""Duas sessões simultâneas tentando o mesmo horário."""

from __future__ import annotations

import threading
import time

import psycopg
import pytest
from psycopg import errors

from conftest import APP_DSN, OWNER_DSN, criar, quando

SALA = "LAB-06"


def _limpar(ids):
    with psycopg.connect(OWNER_DSN) as c:
        c.execute("DELETE FROM reserva WHERE id = ANY(%s)", (ids,))
        c.execute("DELETE FROM log_reserva WHERE reserva_id = ANY(%s)", (ids,))


def _tentar_em_thread(resultado: dict, usuario: int, sala: str, ini: str, fim: str):
    def corpo():
        with psycopg.connect(APP_DSN) as b:
            t0 = time.monotonic()
            try:
                resultado["id"] = criar(b, usuario, sala, quando(ini), quando(fim))
                b.commit()
            except psycopg.Error as e:
                resultado["erro"] = e
            resultado["esperou"] = time.monotonic() - t0
    th = threading.Thread(target=corpo)
    th.start()
    return th


def test_segunda_sessao_espera_e_e_recusada_apos_commit():
    ids = []
    try:
        with psycopg.connect(APP_DSN) as a:
            ids.append(criar(a, 3, SALA, quando("08:00"), quando("10:00")))  # A: ainda sem COMMIT
            res: dict = {}
            th = _tentar_em_thread(res, 2, SALA, "09:00", "11:00")             # B: mesmo horário
            time.sleep(1.0)
            assert th.is_alive(), "B deveria estar bloqueada esperando A"
            a.commit()                                                          # A confirma
            th.join(5)
        assert isinstance(res.get("erro"), errors.ExclusionViolation)
        # B passou pela conferência da function (não enxergava a linha de A, ainda
        # sem COMMIT) e foi barrada pela constraint EXCLUDE, que é a garantia real.
        # A function só troca a mensagem interna da constraint por uma clara.
        assert res["erro"].diag.constraint_name == "sem_conflito"
        assert "Conflito de horário" in res["erro"].diag.message_primary
        assert res["esperou"] >= 0.9
    finally:
        _limpar(ids)


def test_segunda_sessao_consegue_se_a_primeira_desiste():
    ids = []
    try:
        with psycopg.connect(APP_DSN) as a:
            criar(a, 3, SALA, quando("13:00"), quando("15:00"))
            res: dict = {}
            th = _tentar_em_thread(res, 2, SALA, "13:00", "15:00")
            time.sleep(1.0)
            assert th.is_alive()
            a.rollback()                                                        # A desiste
            th.join(5)
        assert "erro" not in res, res.get("erro")
        ids.append(res["id"])
    finally:
        _limpar(ids)


def test_limite_de_reservas_nao_e_furado_por_concorrencia():
    """Usuário com 2 reservas futuras faz 2 pedidos simultâneos em salas diferentes:
    sem o FOR UPDATE no trigger, os dois contariam 2 e ambos passariam (total 4)."""
    with psycopg.connect(OWNER_DSN) as o:
        (uid,) = o.execute(
            "INSERT INTO usuario (nome, email, matricula) "
            "VALUES ('Concorrente', 'concorrente@reservas.edu.br', 'CONC0001') RETURNING id").fetchone()
        ids = [criar(o, uid, "LAB-07", quando(h), quando(h.replace(":00", ":30")))
               for h in ("08:00", "10:00")]
    try:
        with psycopg.connect(APP_DSN) as a:
            ids.append(criar(a, uid, "REU-01", quando("16:00"), quando("17:00")))  # 3ª, sem COMMIT
            res: dict = {}
            th = _tentar_em_thread(res, uid, "REU-02", "16:00", "17:00")          # 4ª, em paralelo
            time.sleep(1.0)
            assert th.is_alive(), "o FOR UPDATE no usuário deveria segurar a 2ª sessão"
            a.commit()
            th.join(5)
        assert "Limite atingido" in res["erro"].diag.message_primary
    finally:
        _limpar(ids)
        with psycopg.connect(OWNER_DSN) as o:
            o.execute("DELETE FROM usuario WHERE id=%s", (uid,))
