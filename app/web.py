"""Interface web mínima do Sistema de Reserva de Salas e Laboratórios.

A aplicação é só uma CASCA: converte o formulário em chamadas ao banco e
mostra o resultado. Não valida conflito de horário, limite de reservas,
capacidade nem duração. Quem decide é o PostgreSQL (EXCLUDE, CHECK,
triggers e functions). Se o banco recusar, a mensagem do RAISE EXCEPTION
aparece na tela como veio.

Conecta como app_reservas, que só pode:
  * SELECT nas views (v_agenda_dia, v_reservas_usuario, v_salas, mv_ocupacao_mensal)
  * EXECUTE nas functions (criar_reserva, cancelar_reserva, atualizar_ocupacao_mensal)

Rodar:  uv run python app/web.py   →   http://127.0.0.1:8000
"""

from __future__ import annotations

import os
from datetime import date, datetime, timedelta
from html import escape
from zoneinfo import ZoneInfo

import psycopg
from fastapi import FastAPI, Form
from fastapi.responses import HTMLResponse

FUSO = ZoneInfo("America/Fortaleza")
DSN_PADRAO = "postgresql://app_reservas:app_dev_123@127.0.0.1:55432/reservas"
INT_MAX = 2**31 - 1  # maior valor do tipo INTEGER do PostgreSQL

app = FastAPI(title="Reserva de Salas", docs_url=None, redoc_url=None)


# ---------------------------------------------------------------------------
# Acesso ao banco: só SQL explícito, sem ORM.
# ---------------------------------------------------------------------------
def conectar() -> psycopg.Connection:
    return psycopg.connect(os.environ.get("RESERVAS_DSN", DSN_PADRAO))


def erro_do_banco(e: psycopg.Error) -> str:
    """Mensagem do RAISE EXCEPTION (e a dica, se houver), sem reinterpretar."""
    diag = e.diag
    msg = diag.message_primary or str(e).strip()
    if diag.message_hint:
        msg += f" Dica: {diag.message_hint}"
    return msg


def salas(conn) -> list[tuple]:
    return conn.execute("SELECT codigo, nome, capacidade FROM v_salas ORDER BY codigo").fetchall()


# ---------------------------------------------------------------------------
# Conversão de entrada (formato apenas; nenhuma regra de negócio)
# ---------------------------------------------------------------------------
def ler_data(texto: str) -> date:
    try:
        return date.fromisoformat(texto.strip())
    except ValueError:
        raise ValueError(f"Data inválida: {texto!r}.") from None


def ler_mes(texto: str) -> date:
    try:
        return datetime.strptime(texto.strip(), "%Y-%m").date()
    except ValueError:
        raise ValueError(f"Mês inválido: {texto!r}.") from None


def ler_inteiro(texto: str, campo: str) -> int:
    try:
        n = int(texto.strip())
    except ValueError:
        raise ValueError(f"{campo} precisa ser um número inteiro.") from None
    if not -INT_MAX - 1 <= n <= INT_MAX:  # não cabe no tipo INTEGER dos parâmetros das functions
        raise ValueError(f"{campo} precisa ser um número inteiro de até 10 dígitos.")
    return n


def juntar(dia: date, hora: str) -> datetime:
    try:
        h = datetime.strptime(hora.strip(), "%H:%M").time()
    except ValueError:
        raise ValueError(f"Hora inválida: {hora!r}.") from None
    return datetime.combine(dia, h, tzinfo=FUSO)


# ---------------------------------------------------------------------------
# HTML
# ---------------------------------------------------------------------------
CSS = """
:root{--fundo:#f6f4ef;--papel:#fff;--tinta:#1d2321;--suave:#5f6763;--linha:#dcd8cf;
--marca:#1f5f4a;--marca-tinta:#fff;--ok:#1f5f4a;--ok-fundo:#e3f0ea;--erro:#9b2c1f;--erro-fundo:#f8e6e2}
@media (prefers-color-scheme:dark){:root{--fundo:#151917;--papel:#1d2220;--tinta:#e8ebe9;
--suave:#a3aba7;--linha:#323936;--marca:#6cc4a1;--marca-tinta:#0f1a15;--ok:#8fd6b8;
--ok-fundo:#1c3329;--erro:#f2a597;--erro-fundo:#3a211c}}
*{box-sizing:border-box}
body{margin:0;background:var(--fundo);color:var(--tinta);font:16px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}
header{border-bottom:1px solid var(--linha);background:var(--papel)}
.faixa{max-width:960px;margin:0 auto;padding:14px 16px;display:flex;flex-wrap:wrap;gap:8px 20px;align-items:center}
.faixa strong{font-size:17px;margin-right:auto}
nav a{color:var(--suave);text-decoration:none;padding:4px 0;border-bottom:2px solid transparent}
nav{display:flex;flex-wrap:wrap;gap:4px 16px}
nav a[aria-current]{color:var(--tinta);border-color:var(--marca)}
main{max-width:960px;margin:0 auto;padding:24px 16px 48px}
h1{font-size:24px;margin:0 0 4px}
.sub{color:var(--suave);margin:0 0 20px}
form.linha{display:flex;flex-wrap:wrap;gap:12px;align-items:end;margin-bottom:20px}
form.grade{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:14px;
background:var(--papel);border:1px solid var(--linha);border-radius:6px;padding:18px;max-width:640px}
form.grade .largo{grid-column:1/-1}
label{display:flex;flex-direction:column;gap:4px;font-size:14px;color:var(--suave)}
input,select{font:inherit;color:var(--tinta);background:var(--papel);border:1px solid var(--linha);
border-radius:4px;padding:7px 9px;min-width:0}
input:focus,select:focus{outline:2px solid var(--marca);outline-offset:1px}
button{font:inherit;font-weight:600;background:var(--marca);color:var(--marca-tinta);border:0;
border-radius:4px;padding:8px 16px;cursor:pointer}
.aviso{border-radius:4px;padding:10px 14px;margin:0 0 18px;max-width:640px}
.aviso.ok{background:var(--ok-fundo);color:var(--ok)}
.aviso.erro{background:var(--erro-fundo);color:var(--erro)}
.rolagem{overflow-x:auto;background:var(--papel);border:1px solid var(--linha);border-radius:6px}
table{border-collapse:collapse;width:100%;font-size:15px}
th,td{text-align:left;padding:8px 12px;border-bottom:1px solid var(--linha);white-space:nowrap}
th{font-size:13px;color:var(--suave);font-weight:600}
tr:last-child td{border-bottom:0}
td.num,th.num{text-align:right;font-variant-numeric:tabular-nums}
.vazio{color:var(--suave);padding:14px}
"""

PAGINAS = [("/", "Agenda"), ("/reservar", "Reservar"), ("/cancelar", "Cancelar"),
           ("/relatorio", "Ocupação"), ("/minhas", "Minhas reservas")]


def pagina(atual: str, titulo: str, sub: str, corpo: str, aviso: tuple[str, str] | None = None) -> HTMLResponse:
    nav = "".join(
        f'<a href="{href}"{" aria-current=page" if href == atual else ""}>{nome}</a>'
        for href, nome in PAGINAS
    )
    caixa = f'<p class="aviso {aviso[0]}" role="status">{escape(aviso[1])}</p>' if aviso else ""
    return HTMLResponse(f"""<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>{escape(titulo)} · Reserva de Salas</title>
<style>{CSS}</style></head><body>
<header><div class="faixa"><strong>Reserva de Salas e Laboratórios</strong><nav>{nav}</nav></div></header>
<main><h1>{escape(titulo)}</h1><p class="sub">{escape(sub)}</p>{caixa}{corpo}</main></body></html>""")


def tabela(linhas: list[tuple], cabecalho: list[str], numericas: set[int] = frozenset()) -> str:
    if not linhas:
        return '<div class="rolagem"><p class="vazio">Nenhum registro.</p></div>'
    th = "".join(f'<th{" class=num" if i in numericas else ""}>{escape(c)}</th>' for i, c in enumerate(cabecalho))
    trs = "".join(
        "<tr>" + "".join(
            f'<td{" class=num" if i in numericas else ""}>{escape("" if v is None else str(v))}</td>'
            for i, v in enumerate(linha)
        ) + "</tr>"
        for linha in linhas
    )
    return f'<div class="rolagem"><table><thead><tr>{th}</tr></thead><tbody>{trs}</tbody></table></div>'


def opcoes_salas(lista: list[tuple], escolhida: str) -> str:
    return "".join(
        f'<option value="{escape(c)}"{" selected" if c == escolhida.upper() else ""}>'
        f"{escape(c)} · {escape(n)} ({cap} lugares)</option>"
        for c, n, cap in lista
    )


def v(texto: str) -> str:
    """Valor seguro para atributo value=""."""
    return escape(texto or "", quote=True)


# ---------------------------------------------------------------------------
# 1. Agenda de uma sala em um dia (view v_agenda_dia)
# ---------------------------------------------------------------------------
@app.get("/", response_class=HTMLResponse)
def agenda(sala: str = "LAB-01", dia: str = ""):
    aviso, corpo_tabela = None, ""
    dia = dia or (date.today() + timedelta(days=1)).isoformat()
    try:
        d = ler_data(dia)
        with conectar() as conn:
            lista = salas(conn)
            linhas = conn.execute(
                """
                SELECT to_char(inicio, 'HH24:MI'), to_char(fim, 'HH24:MI'), reserva_id,
                       responsavel, finalidade, qtd_participantes
                  FROM v_agenda_dia
                 WHERE sala_codigo = upper(%s) AND dia = %s
                 ORDER BY inicio
                """,
                (sala, d),
            ).fetchall()
        corpo_tabela = tabela(linhas, ["Início", "Fim", "Reserva", "Responsável", "Finalidade", "Pessoas"], {2, 5})
    except (psycopg.Error, ValueError) as e:
        lista, aviso = [], ("erro", erro_do_banco(e) if isinstance(e, psycopg.Error) else str(e))
    form = f"""<form class="linha" method="get" action="/">
<label>Sala<select name="sala">{opcoes_salas(lista, sala)}</select></label>
<label>Dia<input type="date" name="dia" value="{v(dia)}"></label>
<button>Ver agenda</button></form>"""
    return pagina("/", "Agenda", "Reservas ativas da sala no dia (view v_agenda_dia).", form + corpo_tabela, aviso)


# ---------------------------------------------------------------------------
# 2. Criar reserva (function criar_reserva)
# ---------------------------------------------------------------------------
def form_reserva(lista, campos: dict[str, str]) -> str:
    c = campos
    return f"""<form class="grade" method="post" action="/reservar">
<label>Seu id de usuário<input name="usuario" inputmode="numeric" value="{v(c.get('usuario', ''))}" required></label>
<label>Sala<select name="sala">{opcoes_salas(lista, c.get('sala', 'LAB-01'))}</select></label>
<label>Dia<input type="date" name="dia" value="{v(c.get('dia', ''))}" required></label>
<label>Início<input type="time" name="inicio" value="{v(c.get('inicio', ''))}" required></label>
<label>Fim<input type="time" name="fim" value="{v(c.get('fim', ''))}" required></label>
<label>Participantes<input name="participantes" inputmode="numeric" value="{v(c.get('participantes', ''))}" required></label>
<label class="largo">Finalidade<input name="finalidade" value="{v(c.get('finalidade', ''))}" required></label>
<div class="largo"><button>Reservar</button></div></form>"""


SUB_RESERVA = "Conflito de horário, capacidade, duração, horário de funcionamento e limite de reservas são conferidos pelo banco."


@app.get("/reservar", response_class=HTMLResponse)
def reservar_form():
    try:
        with conectar() as conn:
            lista, aviso = salas(conn), None
    except psycopg.Error as e:
        lista, aviso = [], ("erro", erro_do_banco(e))
    campos = {"dia": (date.today() + timedelta(days=1)).isoformat()}
    return pagina("/reservar", "Reservar", SUB_RESERVA, form_reserva(lista, campos), aviso)


@app.post("/reservar", response_class=HTMLResponse)
def reservar(usuario: str = Form(""), sala: str = Form(""), dia: str = Form(""), inicio: str = Form(""),
             fim: str = Form(""), participantes: str = Form(""), finalidade: str = Form("")):
    campos = dict(usuario=usuario, sala=sala, dia=dia, inicio=inicio, fim=fim,
                  participantes=participantes, finalidade=finalidade)
    lista: list[tuple] = []
    try:
        d = ler_data(dia)
        ini, fi = juntar(d, inicio), juntar(d, fim)
        uid = ler_inteiro(usuario, "Usuário")
        qtd = ler_inteiro(participantes, "Participantes")
        with conectar() as conn:
            lista = salas(conn)
            with conn.transaction():
                (rid,) = conn.execute(
                    "SELECT criar_reserva(%s, %s, %s, %s, %s, %s)", (uid, sala, ini, fi, qtd, finalidade)
                ).fetchone()
        aviso = ("ok", f"Reserva {rid} criada: {sala.upper()} em {ini:%d/%m/%Y}, das {ini:%H:%M} às {fi:%H:%M}.")
    except psycopg.Error as e:
        aviso = ("erro", erro_do_banco(e))
    except ValueError as e:
        aviso = ("erro", str(e))
    if not lista:
        try:
            with conectar() as conn:
                lista = salas(conn)
        except psycopg.Error:
            pass
    return pagina("/reservar", "Reservar", SUB_RESERVA, form_reserva(lista, campos), aviso)


# ---------------------------------------------------------------------------
# 3. Cancelar reserva (function cancelar_reserva)
# ---------------------------------------------------------------------------
def form_cancelar(campos: dict[str, str]) -> str:
    c = campos
    return f"""<form class="grade" method="post" action="/cancelar">
<label>Id da reserva<input name="reserva" inputmode="numeric" value="{v(c.get('reserva', ''))}" required></label>
<label>Seu id de usuário<input name="usuario" inputmode="numeric" value="{v(c.get('usuario', ''))}" required></label>
<label class="largo">Motivo (opcional)<input name="motivo" value="{v(c.get('motivo', ''))}"></label>
<div class="largo"><button>Cancelar reserva</button></div></form>"""


SUB_CANCELAR = "Só o dono da reserva ou um administrador pode cancelar, e só antes de ela começar."


@app.get("/cancelar", response_class=HTMLResponse)
def cancelar_form(reserva: str = "", usuario: str = ""):
    return pagina("/cancelar", "Cancelar", SUB_CANCELAR, form_cancelar({"reserva": reserva, "usuario": usuario}))


@app.post("/cancelar", response_class=HTMLResponse)
def cancelar(reserva: str = Form(""), usuario: str = Form(""), motivo: str = Form("")):
    campos = dict(reserva=reserva, usuario=usuario, motivo=motivo)
    try:
        rid = ler_inteiro(reserva, "Reserva")
        uid = ler_inteiro(usuario, "Usuário")
        with conectar() as conn, conn.transaction():
            conn.execute("SELECT cancelar_reserva(%s, %s, %s)", (rid, uid, motivo.strip() or None))
        aviso = ("ok", f"Reserva {rid} cancelada. O horário ficou livre.")
    except psycopg.Error as e:
        aviso = ("erro", erro_do_banco(e))
    except ValueError as e:
        aviso = ("erro", str(e))
    return pagina("/cancelar", "Cancelar", SUB_CANCELAR, form_cancelar(campos), aviso)


# ---------------------------------------------------------------------------
# 4. Ocupação por sala no mês (materialized view mv_ocupacao_mensal)
# ---------------------------------------------------------------------------
@app.get("/relatorio", response_class=HTMLResponse)
def relatorio(mes: str = ""):
    mes = mes or date.today().strftime("%Y-%m")
    aviso, corpo_tabela = None, ""
    try:
        m = ler_mes(mes)
        with conectar() as conn:
            with conn.transaction():
                conn.execute("SELECT atualizar_ocupacao_mensal()")
            linhas = conn.execute(
                """
                SELECT sala_codigo, sala_tipo, qtd_reservas, horas_reservadas,
                       taxa_ocupacao || ' %%'
                  FROM mv_ocupacao_mensal
                 WHERE mes = date_trunc('month', %s::date)::date
                 ORDER BY taxa_ocupacao DESC, sala_codigo
                """,
                (m,),
            ).fetchall()
        corpo_tabela = tabela(linhas, ["Sala", "Tipo", "Reservas", "Horas", "Ocupação"], {2, 3, 4})
    except psycopg.Error as e:
        aviso = ("erro", erro_do_banco(e))
    except ValueError as e:
        aviso = ("erro", str(e))
    form = f"""<form class="linha" method="get" action="/relatorio">
<label>Mês<input type="month" name="mes" value="{v(mes)}"></label><button>Ver ocupação</button></form>"""
    return pagina("/relatorio", "Ocupação no mês",
                  "Horas reservadas sobre o horário de funcionamento (07h–22h). Materialized view atualizada a cada consulta.",
                  form + corpo_tabela, aviso)


# ---------------------------------------------------------------------------
# Apoio: reservas de um usuário (view v_reservas_usuario)
# ---------------------------------------------------------------------------
@app.get("/minhas", response_class=HTMLResponse)
def minhas(usuario: str = ""):
    aviso, corpo_tabela = None, ""
    if usuario:
        try:
            uid = ler_inteiro(usuario, "Usuário")
            with conectar() as conn:
                linhas = conn.execute(
                    """
                    SELECT reserva_id, sala_codigo, to_char(inicio, 'DD/MM/YYYY HH24:MI'),
                           to_char(fim, 'HH24:MI'), situacao, finalidade
                      FROM v_reservas_usuario
                     WHERE usuario_id = %s
                     ORDER BY inicio DESC
                     LIMIT 20
                    """,
                    (uid,),
                ).fetchall()
            corpo_tabela = tabela(linhas, ["Reserva", "Sala", "Início", "Fim", "Situação", "Finalidade"], {0})
        except psycopg.Error as e:
            aviso = ("erro", erro_do_banco(e))
        except ValueError as e:
            aviso = ("erro", str(e))
    form = f"""<form class="linha" method="get" action="/minhas">
<label>Seu id de usuário<input name="usuario" inputmode="numeric" value="{v(usuario)}" required></label>
<button>Ver reservas</button></form>"""
    return pagina("/minhas", "Minhas reservas", "Últimas 20 reservas do usuário (view v_reservas_usuario).",
                  form + corpo_tabela, aviso)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="127.0.0.1", port=int(os.environ.get("PORT", "8000")))
