"""Testes da interface web: ela só repassa o que o banco decide.

Rodam contra o banco real, conectando como app_reservas (igual à aplicação).
Testes que criam reservas usam um dia sem carga e apagam o que criaram ao final,
como dono do banco. Casos recusados não gravam nada.
"""

from __future__ import annotations

import re
import sys
from datetime import date, timedelta
from pathlib import Path

import psycopg
import pytest
from fastapi.testclient import TestClient

from conftest import DIA_LIVRE, OWNER_DSN

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
import web  # noqa: E402

AMANHA = (date.today() + timedelta(days=1)).isoformat()  # só para casos recusados


@pytest.fixture(scope="module")
def cliente():
    return TestClient(web.app)


@pytest.mark.parametrize("rota", ["/", "/reservar", "/cancelar", "/relatorio", "/minhas?usuario=3"])
def test_paginas_abrem(cliente, rota):
    r = cliente.get(rota)
    assert r.status_code == 200
    assert "Reserva de Salas e Laboratórios" in r.text


@pytest.fixture
def reserva_web(cliente):
    """Cria reservas pela própria web em DIA_LIVRE e apaga todas ao final."""
    criadas: list[int] = []

    def _criar(sala: str, inicio: str, fim: str, usuario: str = "3") -> int:
        r = cliente.post("/reservar", data=dict(usuario=usuario, sala=sala, dia=DIA_LIVRE.isoformat(),
                                                inicio=inicio, fim=fim, participantes="5",
                                                finalidade="Teste web"))
        m = re.search(r"Reserva (\d+) criada", r.text)
        assert m, r.text
        criadas.append(int(m.group(1)))
        return criadas[-1]

    yield _criar
    with psycopg.connect(OWNER_DSN) as conn:
        conn.execute("DELETE FROM reserva WHERE id = ANY(%s)", (criadas,))
        conn.execute("DELETE FROM log_reserva WHERE reserva_id = ANY(%s)", (criadas,))


def test_agenda_mostra_reservas_da_view(cliente, reserva_web):
    rid = reserva_web("LAB-06", "08:00", "10:00")
    r = cliente.get("/", params={"sala": "LAB-06", "dia": DIA_LIVRE.isoformat()})
    assert "08:00" in r.text and "10:00" in r.text and str(rid) in r.text


def test_conflito_exibe_mensagem_do_banco(cliente, reserva_web):
    reserva_web("LAB-06", "08:00", "10:00")
    r = cliente.post("/reservar", data=dict(usuario="3", sala="LAB-06", dia=DIA_LIVRE.isoformat(),
                                            inicio="09:00", fim="11:00", participantes="5",
                                            finalidade="Outra"))
    assert 'class="aviso erro"' in r.text
    assert "Conflito de horário" in r.text
    assert 'value="Outra"' in r.text  # o formulário mantém o que foi digitado


def test_capacidade_exibe_mensagem_do_banco(cliente):
    r = cliente.post("/reservar", data=dict(usuario="3", sala="REU-03", dia=AMANHA, inicio="09:00",
                                            fim="10:00", participantes="20", finalidade="Teste web"))
    assert 'class="aviso erro"' in r.text
    assert "capacidade" in r.text.lower()


def test_entrada_mal_formada_nao_chega_ao_banco(cliente):
    r = cliente.post("/reservar", data=dict(usuario="abc", sala="LAB-01", dia=AMANHA, inicio="09:00",
                                            fim="10:00", participantes="5", finalidade="x"))
    assert "Usuário precisa ser um número inteiro." in r.text


def test_numero_grande_demais_nao_chega_ao_banco(cliente):
    r = cliente.post("/reservar", data=dict(usuario="99999999999", sala="LAB-01", dia=AMANHA, inicio="09:00",
                                            fim="10:00", participantes="5", finalidade="x"))
    assert "Usuário precisa ser um número inteiro de até 10 dígitos." in r.text


@pytest.mark.parametrize("campos, trecho", [
    (dict(participantes="0"), "participantes deve ser maior que zero"),
    (dict(finalidade="a" * 201), "no máximo 200 caracteres"),
])
def test_limites_das_colunas_exibem_mensagem_do_banco(cliente, campos, trecho):
    dados = dict(usuario="3", sala="LAB-01", dia=DIA_LIVRE.isoformat(), inicio="09:00", fim="10:00",
                 participantes="5", finalidade="Teste web") | campos
    r = cliente.post("/reservar", data=dados)
    assert 'class="aviso erro"' in r.text
    assert trecho in r.text


def test_cancelar_reserva_de_outro_usuario_e_recusado(cliente):
    with psycopg.connect(OWNER_DSN) as conn:
        (rid,) = conn.execute(
            "SELECT id FROM reserva WHERE usuario_id = 2 AND status = 'ATIVA' AND lower(periodo) > now() LIMIT 1"
        ).fetchone()
    r = cliente.post("/cancelar", data=dict(reserva=str(rid), usuario="3", motivo=""))
    assert 'class="aviso erro"' in r.text


def test_criar_e_cancelar_pela_web(cliente, reserva_web):
    rid = reserva_web("LAB-05", "08:00", "09:00")
    dia = DIA_LIVRE.isoformat()
    assert "Teste web" in cliente.get("/", params={"sala": "LAB-05", "dia": dia}).text

    r = cliente.post("/cancelar", data=dict(reserva=str(rid), usuario="3", motivo="teste"))
    assert f"Reserva {rid} cancelada" in r.text
    assert "Teste web" not in cliente.get("/", params={"sala": "LAB-05", "dia": dia}).text


def test_relatorio_lista_salas_do_mes(cliente):
    r = cliente.get("/relatorio", params={"mes": date.today().strftime("%Y-%m")})
    assert "LAB-01" in r.text and "%" in r.text
