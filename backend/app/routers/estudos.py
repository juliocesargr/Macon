"""Estudos e Aprendizagem: o acervo da Loja, filtrado pelo grau do obreiro.

A regra é uma só, vinda de `pode_acessar_grau`: cada um alcança tudo do seu
grau para baixo. Um Mestre (3) vê material de grau 1, 2 e 3; um Companheiro
(2) vê 1 e 2; um Aprendiz (1) vê só o 1.

O gate é aplicado na *consulta*, não só na leitura de um item: um Aprendiz
nunca recebe sequer o título de uma prancha de Mestre.
"""

from datetime import datetime
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api_deps import get_current_user
from app.db.models import MaterialEstudo, Usuario
from app.db.session import get_db
from app.schemas import (
    GRAUS_MACONICOS,
    TIPOS_MATERIAL,
    EstudoOpcoes,
    GrauInfo,
    MaterialEstudoIn,
    MaterialEstudoOut,
    MaterialEstudoUpdate,
    numero_do_grau,
    pode_acessar_grau,
)

router = APIRouter()


def _pode_publicar(current_user: Usuario) -> bool:
    """Curadoria centralizada: só o Venerável Mestre e administradores
    alimentam o acervo — mesma regra da aprovação de eventos."""
    return current_user.perfil_acesso in ("admin", "veneravel_mestre")


def _require_publicador(current_user: Usuario) -> None:
    if not _pode_publicar(current_user):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas o Venerável Mestre ou administradores podem publicar material de estudo",
        )


def _resolve_loja(current_user: Usuario, loja_id: UUID | None) -> UUID | None:
    """Membros usam sempre a própria Loja; um admin sem Loja fixa pode
    escolher via `?loja_id=` (a Loja selecionada na sessão)."""
    if loja_id is not None and current_user.perfil_acesso == "admin":
        return loja_id
    return current_user.loja_id


def _graus_visiveis(current_user: Usuario) -> list[str]:
    return [g for g in GRAUS_MACONICOS if pode_acessar_grau(current_user.grau, g)]


def _com_numero(material: MaterialEstudo) -> MaterialEstudo:
    material.grau_numero = numero_do_grau(material.grau)
    return material


@router.get("/opcoes", response_model=EstudoOpcoes)
def listar_opcoes(current_user: Usuario = Depends(get_current_user)):
    """Tipos de material e os três graus já marcados com o que este obreiro
    alcança — o app usa `liberado` para desabilitar o que ele não pode ver."""
    return EstudoOpcoes(
        tipos=list(TIPOS_MATERIAL),
        graus=[
            GrauInfo(
                numero=numero_do_grau(g),
                nome=g,
                liberado=pode_acessar_grau(current_user.grau, g),
            )
            for g in GRAUS_MACONICOS
        ],
        meu_grau=current_user.grau if current_user.grau in GRAUS_MACONICOS else "Aprendiz",
        meu_grau_numero=numero_do_grau(current_user.grau),
        pode_publicar=_pode_publicar(current_user),
    )


@router.get("/materiais", response_model=list[MaterialEstudoOut])
def listar_materiais(
    grau: str | None = None,
    tipo: str | None = None,
    q: str | None = None,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Acervo da Loja, já cortado pelo grau do obreiro."""
    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        return []

    query = db.query(MaterialEstudo).filter(
        MaterialEstudo.loja_id == resolved_loja_id,
        # O gate de grau entra na consulta: material acima do grau do
        # obreiro não chega nem como título.
        MaterialEstudo.grau.in_(_graus_visiveis(current_user)),
    )

    # Inativo é rascunho/arquivado: só quem publica enxerga.
    if not _pode_publicar(current_user):
        query = query.filter(MaterialEstudo.ativo.is_(True))

    if grau:
        if not pode_acessar_grau(current_user.grau, grau):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Seu grau não alcança o material de {grau}",
            )
        query = query.filter(MaterialEstudo.grau == grau)
    if tipo:
        query = query.filter(MaterialEstudo.tipo == tipo)
    if q:
        termo = f"%{q}%"
        query = query.filter(
            (MaterialEstudo.titulo.ilike(termo)) | (MaterialEstudo.descricao.ilike(termo))
        )

    materiais = query.order_by(MaterialEstudo.criado_em.desc()).all()
    return [_com_numero(m) for m in materiais]


@router.get("/materiais/{material_id}", response_model=MaterialEstudoOut)
def obter_material(
    material_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    material = db.get(MaterialEstudo, material_id)
    if material is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Material não encontrado")

    # Material de outra Loja não existe para este obreiro — 404 em vez de
    # 403 para não revelar que o id é válido em outro acervo.
    if material.loja_id != _resolve_loja(current_user, None) and current_user.perfil_acesso != "admin":
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Material não encontrado")

    if not pode_acessar_grau(current_user.grau, material.grau):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                f"Este material é do grau de {material.grau} e você é "
                f"{current_user.grau or 'Aprendiz'}"
            ),
        )
    if not material.ativo and not _pode_publicar(current_user):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Material não encontrado")

    return _com_numero(material)


@router.post("/materiais", response_model=MaterialEstudoOut, status_code=status.HTTP_201_CREATED)
def criar_material(
    payload: MaterialEstudoIn,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_publicador(current_user)

    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Selecione uma Loja para publicar o material",
        )

    # Quem publica não pode criar material acima do próprio grau: um
    # Venerável Mestre no grau de Companheiro não redige instrução de Mestre.
    if not pode_acessar_grau(current_user.grau, payload.grau):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Você não pode publicar material do grau de {payload.grau}",
        )

    material = MaterialEstudo(
        **payload.model_dump(),
        loja_id=resolved_loja_id,
        criado_por_id=current_user.id,
    )
    db.add(material)
    db.commit()
    db.refresh(material)
    return _com_numero(material)


@router.patch("/materiais/{material_id}", response_model=MaterialEstudoOut)
def atualizar_material(
    material_id: UUID,
    payload: MaterialEstudoUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_publicador(current_user)

    material = db.get(MaterialEstudo, material_id)
    if material is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Material não encontrado")
    if material.loja_id != current_user.loja_id and current_user.perfil_acesso != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode editar o material da própria Loja",
        )

    dados = payload.model_dump(exclude_unset=True)
    if "grau" in dados and dados["grau"] is not None:
        if dados["grau"] not in GRAUS_MACONICOS:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Grau deve ser um de: {', '.join(GRAUS_MACONICOS)}",
            )
        if not pode_acessar_grau(current_user.grau, dados["grau"]):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Você não pode publicar material do grau de {dados['grau']}",
            )
    if "tipo" in dados and dados["tipo"] not in TIPOS_MATERIAL:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Tipo deve ser um de: {', '.join(TIPOS_MATERIAL)}",
        )

    # Revalida a regra "não pode ficar sem conteúdo" com os valores finais,
    # já que o PATCH pode limpar só um dos dois campos.
    conteudo_final = dados.get("conteudo", material.conteudo) or ""
    arquivo_final = dados.get("arquivo_url", material.arquivo_url) or ""
    if not conteudo_final.strip() and not arquivo_final.strip():
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Informe o conteúdo do material ou um arquivo/link",
        )

    for campo, valor in dados.items():
        setattr(material, campo, valor)
    material.atualizado_em = datetime.utcnow()
    db.commit()
    db.refresh(material)
    return _com_numero(material)


@router.delete("/materiais/{material_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_material(
    material_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_publicador(current_user)

    material = db.get(MaterialEstudo, material_id)
    if material is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Material não encontrado")
    if material.loja_id != current_user.loja_id and current_user.perfil_acesso != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode excluir o material da própria Loja",
        )
    db.delete(material)
    db.commit()
