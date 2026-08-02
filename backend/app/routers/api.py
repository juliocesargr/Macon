from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api_deps import get_current_user, require_admin, require_mestre_ou_admin
from app.core.security import hash_password
from app.db.models import Aviso, Loja, Mensalidade, Usuario
from app.db.session import get_db
from app.schemas import (
    CARGOS_MACONICOS,
    GRAUS_MACONICOS,
    PERFIS_VALIDOS,
    AvisoOut,
    LojaIn,
    LojaLogoUpdate,
    LojaOut,
    MensalidadeOut,
    UsuarioIn,
    UsuarioOut,
    UsuarioPhotoUpdate,
    UsuarioUpdate,
)

router = APIRouter()


def _validar_cargo_e_grau(cargo: str | None, grau: str | None) -> None:
    """Cargo e grau são listas fechadas do vocabulário maçônico — texto
    livre aqui vazaria para relatórios e para a regra de acesso a sessões."""
    if cargo and cargo not in CARGOS_MACONICOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"cargo deve ser um de: {', '.join(CARGOS_MACONICOS)}",
        )
    if grau and grau not in GRAUS_MACONICOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"grau deve ser um de: {', '.join(GRAUS_MACONICOS)}",
        )


@router.get("/users", response_model=list[UsuarioOut])
def get_users(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    query = db.query(Usuario)
    if loja_id is not None and current_user.perfil_acesso == "admin":
        # Só o admin pode consultar membros de uma Loja que não é a sua
        # (ex.: ao gerenciar uma Loja específica sem estar vinculado a
        # nenhuma em particular).
        query = query.filter(Usuario.loja_id == loja_id)
    elif current_user.loja_id is not None:
        query = query.filter(Usuario.loja_id == current_user.loja_id)
    return query.order_by(Usuario.nome).all()


@router.post("/users", response_model=UsuarioOut, status_code=status.HTTP_201_CREATED)
def create_user(
    payload: UsuarioIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_admin),
):
    """Cadastro de novos usuários: restrito ao perfil administrador
    ('master'), que é quem atribui o perfil de acesso de cada membro."""
    if payload.perfil_acesso not in PERFIS_VALIDOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"perfil_acesso deve ser um de: {', '.join(PERFIS_VALIDOS)}",
        )
    _validar_cargo_e_grau(payload.cargo, payload.grau)

    # E-mails são sempre normalizados para minúsculo, tanto para evitar
    # contas duplicadas que só diferem em caixa quanto para permitir o
    # login sem diferenciar maiúsculas/minúsculas.
    email = payload.email.strip().lower()
    nickname = payload.nickname.strip().lower() if payload.nickname else None

    if db.query(Usuario).filter(Usuario.email == email).first() is not None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Já existe um usuário com este e-mail"
        )

    if nickname is not None and db.query(Usuario).filter(Usuario.nickname == nickname).first() is not None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Já existe um usuário com este apelido"
        )

    if payload.loja_id is not None and db.get(Loja, payload.loja_id) is None:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Loja inválida")

    usuario = Usuario(
        nome=payload.nome,
        email=email,
        nickname=nickname,
        senha_hash=hash_password(payload.senha),
        perfil_acesso=payload.perfil_acesso,
        loja_id=payload.loja_id,
        cargo=payload.cargo,
        cep=payload.cep,
        cidade=payload.cidade,
        estado=payload.estado,
        cid_macon=payload.cid_macon,
        foto_url=payload.foto_url,
        grau=payload.grau or "Aprendiz",
        status="Ativo",
    )
    db.add(usuario)
    db.commit()
    db.refresh(usuario)
    return usuario


@router.patch("/users/me/photo", response_model=UsuarioOut)
def update_own_photo(
    payload: UsuarioPhotoUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Permite que o próprio usuário troque sua foto de perfil, sem
    precisar de permissão de administrador."""
    current_user.foto_url = payload.foto_url
    db.commit()
    db.refresh(current_user)
    return current_user


@router.patch("/users/{user_id}", response_model=UsuarioOut)
def update_user(
    user_id: UUID,
    payload: UsuarioUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_admin),
):
    """Edita um usuário já cadastrado (perfil de acesso, loja, dados
    pessoais, status, senha). Restrito ao administrador."""
    usuario = db.get(Usuario, user_id)
    if usuario is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Usuário não encontrado")

    dados = payload.model_dump(exclude_unset=True)

    if "perfil_acesso" in dados and dados["perfil_acesso"] not in PERFIS_VALIDOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"perfil_acesso deve ser um de: {', '.join(PERFIS_VALIDOS)}",
        )

    _validar_cargo_e_grau(dados.get("cargo"), dados.get("grau"))

    if "email" in dados:
        email = dados["email"].strip().lower()
        existente = db.query(Usuario).filter(Usuario.email == email, Usuario.id != user_id).first()
        if existente is not None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST, detail="Já existe um usuário com este e-mail"
            )
        dados["email"] = email

    if "nickname" in dados and dados["nickname"] is not None:
        nickname = dados["nickname"].strip().lower()
        existente = db.query(Usuario).filter(Usuario.nickname == nickname, Usuario.id != user_id).first()
        if existente is not None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST, detail="Já existe um usuário com este apelido"
            )
        dados["nickname"] = nickname

    if "loja_id" in dados and dados["loja_id"] is not None:
        if db.get(Loja, dados["loja_id"]) is None:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Loja inválida")

    nova_senha = dados.pop("nova_senha", None)
    if nova_senha:
        usuario.senha_hash = hash_password(nova_senha)

    for field, value in dados.items():
        setattr(usuario, field, value)

    db.commit()
    db.refresh(usuario)
    return usuario


@router.delete("/users/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_user(
    user_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_admin),
):
    """Exclui um usuário. Usado principalmente para recusar um cadastro
    feito via link de convite (status "Pendente"), mas funciona para
    qualquer usuário. Restrito ao administrador."""
    usuario = db.get(Usuario, user_id)
    if usuario is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Usuário não encontrado")
    db.delete(usuario)
    db.commit()


@router.get("/loja", response_model=LojaOut)
def get_loja(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Retorna a loja do usuário logado. Administradores sem loja
    fixa (ex.: a conta principal) podem consultar uma loja específica
    passando `?loja_id=`."""
    if loja_id is not None and current_user.perfil_acesso == "admin":
        loja = db.get(Loja, loja_id)
    else:
        loja = current_user.loja

    if loja is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Nenhuma loja vinculada a este usuário. Selecione ou cadastre uma loja.",
        )
    return loja


@router.get("/lojas", response_model=list[LojaOut])
def list_lojas(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_admin),
):
    """Lista todas as lojas cadastrados, usado pelo admin ao criar
    novos usuários ou lojas."""
    return db.query(Loja).order_by(Loja.nome).all()


@router.post("/lojas", response_model=LojaOut, status_code=status.HTTP_201_CREATED)
def create_loja(
    payload: LojaIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_admin),
):
    if db.query(Loja).filter(Loja.numero == payload.numero).first() is not None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Já existe uma loja com este número"
        )

    loja = Loja(**payload.model_dump())
    db.add(loja)
    db.commit()
    db.refresh(loja)
    return loja


@router.patch("/lojas/{loja_id}", response_model=LojaOut)
def update_loja(
    loja_id: UUID,
    payload: LojaIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_mestre_ou_admin),
):
    """Edita os dados da loja (história, contatos, etc.). Restrito ao
    Venerável Mestre/admin do própria loja ou a qualquer admin."""
    loja = db.get(Loja, loja_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrado")
    if current_user.perfil_acesso != "admin" and current_user.loja_id != loja.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode editar a loja ao qual pertence",
        )

    for field, value in payload.model_dump().items():
        setattr(loja, field, value)
    db.commit()
    db.refresh(loja)
    return loja


@router.patch("/lojas/{loja_id}/logo", response_model=LojaOut)
def update_loja_logo(
    loja_id: UUID,
    payload: LojaLogoUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_mestre_ou_admin),
):
    """Troca a logo da loja. Mesma regra de acesso do restante da
    edição da loja: admin de qualquer loja, ou Venerável Mestre
    do próprio."""
    loja = db.get(Loja, loja_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrado")
    if current_user.perfil_acesso != "admin" and current_user.loja_id != loja.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode editar a loja ao qual pertence",
        )

    loja.logo_url = payload.logo_url
    db.commit()
    db.refresh(loja)
    return loja


@router.get("/dues", response_model=list[MensalidadeOut])
def get_dues(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    return (
        db.query(Mensalidade)
        .filter(Mensalidade.usuario_id == current_user.id)
        .order_by(Mensalidade.mes_referencia.desc())
        .all()
    )


@router.get("/announcements", response_model=list[AvisoOut])
def get_announcements(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    return db.query(Aviso).order_by(Aviso.data_publicacao.desc()).all()
