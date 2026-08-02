from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api_deps import require_admin
from app.core.security import create_invite_token, decode_invite_token, hash_password
from app.db.models import Loja, Notificacao, Usuario
from app.db.session import get_db
from app.schemas import LojaPublicOut, ConviteInfoOut, ConviteOut, ConviteRegisterIn, UsuarioOut

router = APIRouter()


@router.get("/lojas", response_model=list[LojaPublicOut])
def list_public_lojas(db: Session = Depends(get_db)):
    """Endpoint público: lista as lojas para o seletor da tela de
    cadastro externo, permitindo trocar a loja sugerido pelo convite."""
    return db.query(Loja).order_by(Loja.nome).all()


@router.post("", response_model=ConviteOut)
def create_invite(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_admin),
):
    """Gera um link de convite para a loja ativa do admin (ou para a
    loja escolhida, no caso do admin sem loja fixa). Qualquer
    pessoa com o link pode se cadastrar; o cadastro entra como "Pendente"
    até um administrador aprovar."""
    resolved_loja_id = loja_id if current_user.perfil_acesso == "admin" and loja_id else current_user.loja_id
    if resolved_loja_id is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Selecione uma loja para gerar o convite",
        )

    loja = db.get(Loja, resolved_loja_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrado")

    token = create_invite_token(str(loja.id))
    return ConviteOut(token=token, loja_id=loja.id, loja_nome=loja.nome)


@router.get("/{token}", response_model=ConviteInfoOut)
def get_invite_info(token: str, db: Session = Depends(get_db)):
    """Endpoint público: usado pela tela de cadastro para confirmar que o
    link é válido e mostrar qual loja a pessoa está entrando."""
    loja_id = decode_invite_token(token)
    if loja_id is None:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Convite inválido ou expirado")

    loja = db.get(Loja, UUID(loja_id))
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrado")
    return ConviteInfoOut(loja_id=loja.id, loja_nome=loja.nome)


def _notificar_admins_cadastro_pendente(db: Session, usuario: Usuario, loja: Loja) -> None:
    """Avisa os administradores (da loja escolhida, mais os admins sem
    loja fixa, que supervisionam todos) que há um cadastro novo
    aguardando aprovação."""
    admins = (
        db.query(Usuario)
        .filter(
            Usuario.perfil_acesso == "admin",
            (Usuario.loja_id == loja.id) | (Usuario.loja_id.is_(None)),
        )
        .all()
    )
    if not admins:
        return

    mensagem = f'Novo cadastro pendente de aprovação: "{usuario.nome}" ({loja.nome})'
    db.add_all(
        [
            Notificacao(usuario_id=admin.id, tipo="cadastro_pendente", mensagem=mensagem)
            for admin in admins
        ]
    )
    db.commit()


@router.post("/{token}/register", response_model=UsuarioOut, status_code=status.HTTP_201_CREATED)
def register_via_invite(token: str, payload: ConviteRegisterIn, db: Session = Depends(get_db)):
    """Cadastro público via link de convite. O usuário nasce com
    status "Pendente" — só passa a poder logar depois que um administrador
    aprovar (ver PATCH /users/{id}). A loja sugerido pelo convite pode
    ser trocado por qualquer outro através de `payload.loja_id`."""
    token_loja_id = decode_invite_token(token)
    if token_loja_id is None:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Convite inválido ou expirado")

    loja_id = payload.loja_id or UUID(token_loja_id)
    loja = db.get(Loja, loja_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrado")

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

    usuario = Usuario(
        nome=payload.nome,
        email=email,
        nickname=nickname,
        senha_hash=hash_password(payload.senha),
        perfil_acesso="membro",
        loja_id=loja.id,
        cep=payload.cep,
        cidade=payload.cidade,
        estado=payload.estado,
        status="Pendente",
    )
    db.add(usuario)
    db.commit()
    db.refresh(usuario)

    _notificar_admins_cadastro_pendente(db, usuario, loja)
    return usuario
