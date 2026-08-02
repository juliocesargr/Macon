from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api_deps import get_current_user
from app.db.models import Comentario, Notificacao, PostLike, SocialPost, Usuario
from app.db.session import get_db
from app.schemas import (
    ComentarioIn,
    ComentarioOut,
    LikeToggleOut,
    SocialPostIn,
    SocialPostOut,
    SocialPostUpdate,
    UsuarioOut,
)

router = APIRouter()


def _pode_editar_post(current_user: Usuario, post: SocialPost) -> bool:
    return current_user.perfil_acesso == "admin" or current_user.id == post.usuario_id


def _notificar_autor(db: Session, post: SocialPost, current_user: Usuario, tipo: str, mensagem: str) -> None:
    """Avisa quem publicou o post sobre uma curtida ou comentário —
    exceto quando a própria pessoa curte/comenta na própria publicação."""
    if current_user.id == post.usuario_id:
        return
    db.add(Notificacao(usuario_id=post.usuario_id, tipo=tipo, mensagem=mensagem))
    db.commit()


def _to_post_out(post: SocialPost, current_user: Usuario) -> SocialPostOut:
    curtido_por_mim = any(like.usuario_id == current_user.id for like in post.curtidas)
    return SocialPostOut(
        id=post.id,
        usuario_id=post.usuario_id,
        evento_id=post.evento_id,
        conteudo=post.conteudo,
        imagem_url=post.imagem_url,
        data_publicacao=post.data_publicacao,
        autor=UsuarioOut.model_validate(post.autor),
        curtidas_count=len(post.curtidas),
        curtido_por_mim=curtido_por_mim,
        comentarios_count=len(post.comentarios),
    )


@router.get("/posts", response_model=list[SocialPostOut])
def list_posts(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    posts = db.query(SocialPost).order_by(SocialPost.data_publicacao.desc()).all()
    return [_to_post_out(p, current_user) for p in posts]


@router.post("/posts", response_model=SocialPostOut, status_code=status.HTTP_201_CREATED)
def create_post(
    payload: SocialPostIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    post = SocialPost(
        usuario_id=current_user.id,
        conteudo=payload.conteudo,
        imagem_url=payload.imagem_url,
        evento_id=payload.evento_id,
    )
    db.add(post)
    db.commit()
    db.refresh(post)
    return _to_post_out(post, current_user)


@router.patch("/posts/{post_id}", response_model=SocialPostOut)
def update_post(
    post_id: UUID,
    payload: SocialPostUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Edita uma publicação. Restrito a quem a publicou ou a administradores."""
    post = db.get(SocialPost, post_id)
    if post is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Publicação não encontrada")
    if not _pode_editar_post(current_user, post):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Somente quem publicou ou um administrador pode editar esta publicação",
        )

    dados = payload.model_dump(exclude_unset=True)
    for field, value in dados.items():
        setattr(post, field, value)

    db.commit()
    db.refresh(post)
    return _to_post_out(post, current_user)


@router.delete("/posts/{post_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_post(
    post_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Exclui uma publicação. Restrito a quem a publicou ou a administradores."""
    post = db.get(SocialPost, post_id)
    if post is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Publicação não encontrada")
    if not _pode_editar_post(current_user, post):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Somente quem publicou ou um administrador pode excluir esta publicação",
        )
    db.delete(post)
    db.commit()


@router.post("/posts/{post_id}/like", response_model=LikeToggleOut)
def toggle_like(
    post_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    post = db.get(SocialPost, post_id)
    if post is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Publicação não encontrada")

    existing = (
        db.query(PostLike)
        .filter(PostLike.post_id == post.id, PostLike.usuario_id == current_user.id)
        .first()
    )
    if existing is not None:
        db.delete(existing)
        curtido = False
    else:
        db.add(PostLike(post_id=post.id, usuario_id=current_user.id))
        curtido = True

    db.commit()
    db.refresh(post)

    if curtido:
        _notificar_autor(
            db,
            post,
            current_user,
            "curtida",
            f'{current_user.nome} curtiu sua publicação: "{post.conteudo[:60]}"',
        )

    return LikeToggleOut(curtidas_count=len(post.curtidas), curtido_por_mim=curtido)


@router.get("/posts/{post_id}/comments", response_model=list[ComentarioOut])
def list_comments(
    post_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    post = db.get(SocialPost, post_id)
    if post is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Publicação não encontrada")
    return post.comentarios


@router.post(
    "/posts/{post_id}/comments",
    response_model=ComentarioOut,
    status_code=status.HTTP_201_CREATED,
)
def create_comment(
    post_id: UUID,
    payload: ComentarioIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    post = db.get(SocialPost, post_id)
    if post is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Publicação não encontrada")

    comment = Comentario(
        post_id=post.id, usuario_id=current_user.id, conteudo=payload.conteudo
    )
    db.add(comment)
    db.commit()
    db.refresh(comment)

    _notificar_autor(
        db,
        post,
        current_user,
        "comentario",
        f'{current_user.nome} comentou na sua publicação: "{payload.conteudo[:60]}"',
    )

    return comment


@router.get("/users/search", response_model=list[UsuarioOut])
def search_users(
    q: str = "",
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Usado pela sugestão de menções (@) na composição de publicações."""
    query = db.query(Usuario)
    if current_user.loja_id is not None:
        query = query.filter(Usuario.loja_id == current_user.loja_id)
    if q:
        query = query.filter(Usuario.nome.ilike(f"%{q}%"))
    return query.order_by(Usuario.nome).limit(10).all()
