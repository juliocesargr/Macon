"""Aba Visita: cadastro de Lojas externas e registro das visitas do obreiro.

Duas entidades distintas convivem aqui:

* `LojaExterna` — o registro de identificação de uma Loja que não usa o app.
  É um cadastro *compartilhado*: uma Loja cadastrada por um irmão aparece
  para todos, para não encher o banco de duplicatas da mesma Loja.
* `Visita` — o comparecimento de um obreiro específico àquela Loja numa
  data. É *pessoal*: cada um só enxerga e edita as próprias visitas.
"""

from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.api_deps import get_current_user
from app.db.models import LojaExterna, Usuario, Visita
from app.db.session import get_db
from app.schemas import (
    GRAUS_MACONICOS,
    POTENCIAS_MACONICAS,
    RITOS_MACONICOS,
    TIPOS_SESSAO,
    LojaExternaIn,
    LojaExternaOut,
    LojaExternaUpdate,
    VisitaIn,
    VisitaOpcoes,
    VisitaOut,
    VisitaUpdate,
    pode_assistir_sessao,
)

router = APIRouter()


def _pode_editar_loja(current_user: Usuario, loja: LojaExterna) -> bool:
    """A Loja externa é um cadastro coletivo, então só quem a cadastrou (ou
    um admin) corrige os dados — evita que um irmão sobrescreva o registro
    que outro fez."""
    return current_user.perfil_acesso == "admin" or current_user.id == loja.criado_por_id


def _com_total_visitas(loja: LojaExterna, db: Session, usuario_id: UUID) -> LojaExterna:
    """Anexa quantas visitas o usuário logado já fez a esta Loja — usado na
    lista para marcar as Lojas que ele já conhece."""
    loja.total_visitas = (
        db.query(func.count(Visita.id))
        .filter(Visita.loja_externa_id == loja.id, Visita.usuario_id == usuario_id)
        .scalar()
        or 0
    )
    return loja


@router.get("/opcoes", response_model=VisitaOpcoes)
def listar_opcoes():
    """Listas fixas que alimentam os selects do formulário."""
    return VisitaOpcoes(
        ritos=list(RITOS_MACONICOS),
        potencias=list(POTENCIAS_MACONICAS),
        tipos_sessao=list(TIPOS_SESSAO),
        graus=list(GRAUS_MACONICOS),
    )


## Lojas externas ##############################################################


@router.get("/lojas", response_model=list[LojaExternaOut])
def listar_lojas(
    q: str | None = None,
    estado: str | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Lojas cadastradas, com busca por nome/oriente e filtro por UF."""
    query = db.query(LojaExterna)
    if q:
        termo = f"%{q}%"
        query = query.filter(
            (LojaExterna.nome.ilike(termo)) | (LojaExterna.oriente.ilike(termo))
        )
    if estado:
        query = query.filter(LojaExterna.estado == estado.upper())
    lojas = query.order_by(LojaExterna.nome).all()
    return [_com_total_visitas(loja, db, current_user.id) for loja in lojas]


@router.post("/lojas", response_model=LojaExternaOut, status_code=status.HTTP_201_CREATED)
def criar_loja(
    payload: LojaExternaIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    duplicada = (
        db.query(LojaExterna)
        .filter(
            LojaExterna.numero == payload.numero,
            LojaExterna.potencia == payload.potencia,
        )
        .first()
    )
    if duplicada is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Já existe a Loja '{duplicada.nome}' nº {duplicada.numero} "
                f"nesta potência (Oriente de {duplicada.oriente})"
            ),
        )
    loja = LojaExterna(**payload.model_dump(), criado_por_id=current_user.id)
    db.add(loja)
    db.commit()
    db.refresh(loja)
    return _com_total_visitas(loja, db, current_user.id)


@router.patch("/lojas/{loja_externa_id}", response_model=LojaExternaOut)
def atualizar_loja(
    loja_externa_id: UUID,
    payload: LojaExternaUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    loja = db.get(LojaExterna, loja_externa_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrada")
    if not _pode_editar_loja(current_user, loja):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas quem cadastrou a Loja ou um administrador pode editá-la",
        )

    dados = payload.model_dump(exclude_unset=True)
    if "rito" in dados and dados["rito"] not in RITOS_MACONICOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Rito deve ser um de: {', '.join(RITOS_MACONICOS)}",
        )
    if "potencia" in dados and dados["potencia"] not in POTENCIAS_MACONICAS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Potência deve ser uma de: {', '.join(POTENCIAS_MACONICAS)}",
        )
    if "estado" in dados and dados["estado"]:
        dados["estado"] = dados["estado"].upper()

    # Mexer em número ou potência pode colidir com outra Loja já cadastrada.
    novo_numero = dados.get("numero", loja.numero)
    nova_potencia = dados.get("potencia", loja.potencia)
    if (novo_numero, nova_potencia) != (loja.numero, loja.potencia):
        colisao = (
            db.query(LojaExterna)
            .filter(
                LojaExterna.numero == novo_numero,
                LojaExterna.potencia == nova_potencia,
                LojaExterna.id != loja.id,
            )
            .first()
        )
        if colisao is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Já existe a Loja '{colisao.nome}' com este número nesta potência",
            )

    for campo, valor in dados.items():
        setattr(loja, campo, valor)
    db.commit()
    db.refresh(loja)
    return _com_total_visitas(loja, db, current_user.id)


@router.delete("/lojas/{loja_externa_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_loja(
    loja_externa_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    loja = db.get(LojaExterna, loja_externa_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrada")
    if not _pode_editar_loja(current_user, loja):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas quem cadastrou a Loja ou um administrador pode excluí-la",
        )
    # A Loja é cadastro compartilhado: se qualquer irmão já registrou visita
    # a ela, apagá-la levaria junto o histórico de outra pessoa.
    total = db.query(func.count(Visita.id)).filter(Visita.loja_externa_id == loja.id).scalar() or 0
    if total > 0:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Esta Loja já tem {total} visita(s) registrada(s) e não pode ser excluída",
        )
    db.delete(loja)
    db.commit()


## Visitas #####################################################################


@router.get("/", response_model=list[VisitaOut])
def listar_visitas(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Histórico de visitas do próprio usuário, da mais recente para a mais
    antiga."""
    return (
        db.query(Visita)
        .filter(Visita.usuario_id == current_user.id)
        .order_by(Visita.data.desc(), Visita.criado_em.desc())
        .all()
    )


@router.post("/", response_model=VisitaOut, status_code=status.HTTP_201_CREATED)
def criar_visita(
    payload: VisitaIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    loja = db.get(LojaExterna, payload.loja_externa_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrada")

    if not pode_assistir_sessao(current_user.grau, payload.grau_sessao):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                f"Um {current_user.grau or 'Aprendiz'} não pode assistir a uma "
                f"sessão no grau de {payload.grau_sessao}"
            ),
        )

    # Mesma Loja, mesmo dia, mesmo obreiro: é a mesma visita registrada duas
    # vezes (a constraint no banco garante, mas aqui a mensagem é legível).
    ja_existe = (
        db.query(Visita)
        .filter(
            Visita.usuario_id == current_user.id,
            Visita.loja_externa_id == loja.id,
            Visita.data == payload.data,
        )
        .first()
    )
    if ja_existe is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Você já registrou uma visita a esta Loja em {payload.data.strftime('%d/%m/%Y')}",
        )

    visita = Visita(**payload.model_dump(), usuario_id=current_user.id)
    db.add(visita)
    db.commit()
    db.refresh(visita)
    return visita


@router.patch("/{visita_id}", response_model=VisitaOut)
def atualizar_visita(
    visita_id: UUID,
    payload: VisitaUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    visita = db.get(Visita, visita_id)
    if visita is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")
    # O histórico é pessoal — nem admin edita a visita de outro obreiro.
    if visita.usuario_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode editar as próprias visitas",
        )

    dados = payload.model_dump(exclude_unset=True)
    # Revalida com os valores finais, já que o PATCH pode mudar só um dos
    # campos que se condicionam (grau x tipo de sessão).
    nova_data = dados.get("data", visita.data)
    novo_grau = dados.get("grau_sessao", visita.grau_sessao)
    novo_tipo = dados.get("tipo_sessao", visita.tipo_sessao)

    try:
        VisitaIn(
            loja_externa_id=visita.loja_externa_id,
            data=nova_data,
            grau_sessao=novo_grau,
            tipo_sessao=novo_tipo,
        )
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc))

    if not pode_assistir_sessao(current_user.grau, novo_grau):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                f"Um {current_user.grau or 'Aprendiz'} não pode assistir a uma "
                f"sessão no grau de {novo_grau}"
            ),
        )

    if nova_data != visita.data:
        colisao = (
            db.query(Visita)
            .filter(
                Visita.usuario_id == current_user.id,
                Visita.loja_externa_id == visita.loja_externa_id,
                Visita.data == nova_data,
                Visita.id != visita.id,
            )
            .first()
        )
        if colisao is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Você já registrou uma visita a esta Loja em {nova_data.strftime('%d/%m/%Y')}",
            )

    for campo, valor in dados.items():
        setattr(visita, campo, valor)
    db.commit()
    db.refresh(visita)
    return visita


@router.delete("/{visita_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_visita(
    visita_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    visita = db.get(Visita, visita_id)
    if visita is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")
    if visita.usuario_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode excluir as próprias visitas",
        )
    db.delete(visita)
    db.commit()
