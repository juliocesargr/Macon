"""Popula o banco com dados fictícios para desenvolvimento e testes."""
from datetime import date, datetime, time, timedelta

from app.core.security import hash_password
from app.db.models import (
    Aviso,
    Loja,
    Comentario,
    Evento,
    LancamentoFinanceiro,
    LojaExterna,
    MaterialEstudo,
    Mensalidade,
    PostLike,
    Presenca,
    SocialPost,
    Usuario,
    Visita,
)
from app.db.session import SessionLocal, init_db

# Cumpre a política de senha do app, para o mesmo valor servir tanto no
# seed quanto num cadastro feito pela API.
SENHA_PADRAO = "Macon@123"


def seed() -> None:
    init_db()
    db = SessionLocal()
    try:
        if db.query(Loja).first() is not None:
            print("Banco já populado, nada a fazer.")
            return

        loja = Loja(
            nome="Cavaleiros da Luz",
            numero=123,
            cidade="São Paulo",
            estado="SP",
            historia=(
                "Fundada em 1995, a Loja Cavaleiros da Luz tem uma longa "
                "tradição de formar obreiros na nossa comunidade, à luz das "
                "virtudes da Ordem: Liberdade, Igualdade e Fraternidade."
            ),
            contatos="contato@cavaleirosdaluz123.org.br",
        )
        db.add(loja)
        db.flush()

        usuarios_data = [
            dict(
                nome="João Silva",
                email="joao.silva@macon.org",
                nickname="joaosilva",
                cargo="Venerável Mestre",
                perfil_acesso="veneravel_mestre",
                foto_url="https://i.pravatar.cc/150?img=11",
                cid_macon="DM-000123",
                grau="Mestre",
            ),
            dict(
                nome="Pedro Alves",
                email="pedro.alves@macon.org",
                nickname="pedroalves",
                cargo="Primeiro Vigilante",
                perfil_acesso="membro",
                foto_url="https://i.pravatar.cc/150?img=12",
                cid_macon="DM-000124",
                grau="Mestre",
            ),
            dict(
                nome="Lucas Mendes",
                email="lucas.mendes@macon.org",
                nickname="lucasmendes",
                cargo="Sem cargo",
                perfil_acesso="membro",
                foto_url="https://i.pravatar.cc/150?img=13",
                cid_macon="DM-000125",
                # Aprendiz de propósito: é com ele que dá para ver a regra de
                # grau barrando o registro de visita a sessão de Mestre.
                grau="Aprendiz",
            ),
            dict(
                nome="Rafael Costa",
                email="rafael.costa@macon.org",
                nickname="rafaelcosta",
                cargo="Secretário",
                perfil_acesso="admin",
                foto_url="https://i.pravatar.cc/150?img=14",
                cid_macon="DM-000010",
                grau="Mestre",
            ),
            dict(
                nome="Marcos Souza",
                email="visitante@macon.org",
                nickname="visitante",
                cargo="Sem cargo",
                perfil_acesso="visitante",
                foto_url="https://i.pravatar.cc/150?img=15",
                cid_macon=None,
                grau="Companheiro",
            ),
        ]

        usuarios = []
        for data in usuarios_data:
            usuario = Usuario(
                loja_id=loja.id,
                nome=data["nome"],
                email=data["email"],
                nickname=data["nickname"],
                senha_hash=hash_password(SENHA_PADRAO),
                cidade="São Paulo",
                estado="SP",
                cargo=data["cargo"],
                foto_url=data["foto_url"],
                perfil_acesso=data["perfil_acesso"],
                cid_macon=data["cid_macon"],
                grau=data["grau"],
                status="Ativo",
            )
            usuarios.append(usuario)
            db.add(usuario)
        db.flush()

        eventos_data = [
            dict(
                titulo="Reunião Ordinária",
                descricao="Reunião ritualística padrão. Traje: Capa.",
                data=date.today() + timedelta(days=2),
                hora=time(20, 0),
                local="Loja Maçônica Luz e Verdade",
                tipo="reuniao_ordinaria",
                limite_participantes=None,
            ),
            dict(
                titulo="Ação Filantrópica - Agasalhos",
                descricao=(
                    "Arrecadação e distribuição de agasalhos para pessoas em "
                    "situação de vulnerabilidade."
                ),
                data=date.today() + timedelta(days=4),
                hora=time(9, 0),
                local="Praça Central",
                tipo="beneficente",
                limite_participantes=30,
            ),
            dict(
                titulo="Congresso Regional",
                descricao=(
                    "Encontro de todas as lojas da região para "
                    "palestras e confraternização."
                ),
                data=date.today() + timedelta(days=15),
                hora=time(8, 30),
                local="Clube de Campo",
                tipo="congresso",
                limite_participantes=200,
            ),
        ]

        eventos = []
        for data in eventos_data:
            evento = Evento(
                loja_id=loja.id,
                organizador_id=usuarios[0].id,
                status="aprovado",
                aprovado_por_id=usuarios[0].id,
                aprovado_em=datetime.utcnow(),
                **data,
            )
            eventos.append(evento)
            db.add(evento)
        db.flush()

        for evento in eventos[:1]:
            for usuario in usuarios[:3]:
                db.add(
                    Presenca(
                        evento_id=evento.id,
                        usuario_id=usuario.id,
                        status="Presente",
                    )
                )

        meses = ["05/2026", "06/2026", "07/2026"]
        for usuario in usuarios:
            for i, mes in enumerate(meses):
                status = "Pago" if i < 2 else "Pendente"
                db.add(
                    Mensalidade(
                        usuario_id=usuario.id,
                        mes_referencia=mes,
                        valor=50.0,
                        status=status,
                        data_pagamento=datetime.utcnow() if status == "Pago" else None,
                    )
                )

        avisos_data = [
            dict(
                titulo="Prazo para Taxa de Capitação",
                conteudo=(
                    "O prazo final para o pagamento da taxa de capitação "
                    "anual encerra no final deste mês."
                ),
                autor_id=usuarios[3].id,
            ),
            dict(
                titulo="Nova Diretoria Regional Eleita",
                conteudo="Parabenizamos os novos Veneráveis Mestres eleitos.",
                autor_id=usuarios[0].id,
            ),
        ]
        for data in avisos_data:
            db.add(Aviso(**data))

        posts_data = [
            dict(
                usuario_id=usuarios[1].id,
                conteudo=(
                    "Excelente Cerimônia de Iniciação hoje! Parabéns aos "
                    f"novos irmãos que ingressaram na Ordem Maçon, @{usuarios[2].nome}! "
                    "Que as Sete Virtudes guiem seus caminhos."
                ),
                imagem_url="https://images.unsplash.com/photo-1511632765486-a01980e01a18?q=80&w=2070&auto=format&fit=crop",
            ),
            dict(
                usuario_id=usuarios[0].id,
                conteudo=(
                    "Lembrando a todos da nossa Ação Filantrópica de "
                    "arrecadação de agasalhos neste sábado. Contamos com a "
                    "presença de todos da loja!"
                ),
            ),
            dict(
                usuario_id=usuarios[2].id,
                conteudo=(
                    "Muito orgulho de pertencer a esta fraternidade. Uma "
                    "vez Maçon, sempre Maçon!"
                ),
            ),
        ]
        posts = []
        for data in posts_data:
            post = SocialPost(**data)
            posts.append(post)
            db.add(post)
        db.flush()

        # Curtidas de exemplo
        for usuario in usuarios[:4]:
            db.add(PostLike(post_id=posts[0].id, usuario_id=usuario.id))
        for usuario in usuarios[:2]:
            db.add(PostLike(post_id=posts[2].id, usuario_id=usuario.id))

        # Comentários de exemplo, incluindo uma menção com @
        db.add(
            Comentario(
                post_id=posts[0].id,
                usuario_id=usuarios[3].id,
                conteudo=f"Parabéns a todos, especialmente @{usuarios[1].nome}!",
            )
        )
        db.add(
            Comentario(
                post_id=posts[0].id,
                usuario_id=usuarios[2].id,
                conteudo="Muito feliz por ter participado!",
            )
        )

        # Lançamentos financeiros de exemplo
        lancamentos_data = [
            dict(
                tipo="receita",
                categoria="Mensalidades",
                descricao="Recebimento de mensalidades de julho",
                valor=250.0,
                status="recebido",
                data_vencimento=date.today() - timedelta(days=5),
                data_pagamento=datetime.utcnow() - timedelta(days=4),
                evento_id=None,
            ),
            dict(
                tipo="despesa",
                categoria="Eventos",
                descricao="Compra de agasalhos para ação filantrópica",
                valor=180.0,
                status="pago",
                data_vencimento=date.today() - timedelta(days=1),
                data_pagamento=datetime.utcnow() - timedelta(days=1),
                evento_id=eventos[1].id,
            ),
            dict(
                tipo="despesa",
                categoria="Manutenção",
                descricao="Aluguel do salão para reunião ordinária",
                valor=300.0,
                status="pendente",
                data_vencimento=date.today() + timedelta(days=3),
                data_pagamento=None,
                evento_id=eventos[0].id,
            ),
            dict(
                tipo="receita",
                categoria="Doações",
                descricao="Doação de apoiador da loja",
                valor=500.0,
                status="pendente",
                data_vencimento=date.today() + timedelta(days=10),
                data_pagamento=None,
                evento_id=None,
            ),
        ]
        for data in lancamentos_data:
            db.add(
                LancamentoFinanceiro(
                    loja_id=loja.id,
                    criado_por_id=usuarios[3].id,
                    **data,
                )
            )

        lojas_externas_data = [
            dict(
                nome="Luz e Verdade",
                numero=45,
                oriente="Campinas",
                estado="SP",
                rito="Rito Escocês Antigo e Aceito",
                potencia="GOB - Grande Oriente do Brasil",
                funcionamento="2ª e 4ª quinta-feira, 20h",
            ),
            dict(
                nome="Estrela do Oriente",
                numero=88,
                oriente="Rio de Janeiro",
                estado="RJ",
                rito="Rito Brasileiro",
                potencia="GLMEB - Grande Loja Maçônica",
                funcionamento="Todas as terças-feiras, 19h30",
            ),
            dict(
                nome="Acácia do Sul",
                numero=207,
                oriente="Porto Alegre",
                estado="RS",
                rito="Rito de York",
                potencia="COMAB - Confederação da Maçonaria Simbólica do Brasil",
            ),
        ]
        lojas_externas = []
        for data in lojas_externas_data:
            loja_ext = LojaExterna(criado_por_id=usuarios[0].id, **data)
            lojas_externas.append(loja_ext)
            db.add(loja_ext)
        db.flush()

        # Visitas do Venerável Mestre (grau Mestre, então pode tudo) e uma do
        # Aprendiz, necessariamente em sessão de Aprendiz.
        visitas_data = [
            dict(
                usuario_id=usuarios[0].id,
                loja_externa_id=lojas_externas[0].id,
                data=date.today() - timedelta(days=30),
                grau_sessao="Mestre",
                tipo_sessao="Magna de Exaltação",
                observacoes="Recebido pelo Chanceler. Prancha de visita assinada.",
            ),
            dict(
                usuario_id=usuarios[0].id,
                loja_externa_id=lojas_externas[1].id,
                data=date.today() - timedelta(days=12),
                grau_sessao="Aprendiz",
                tipo_sessao="Ordinária",
            ),
            dict(
                usuario_id=usuarios[2].id,
                loja_externa_id=lojas_externas[0].id,
                data=date.today() - timedelta(days=5),
                grau_sessao="Aprendiz",
                tipo_sessao="Ordinária",
                observacoes="Primeira visita como Aprendiz.",
            ),
        ]
        for data in visitas_data:
            db.add(Visita(**data))

        # Acervo de estudos: pelo menos um material por grau, para dar para
        # ver o corte de acesso funcionando (o Aprendiz só enxerga o de
        # grau 1, o Companheiro os de 1 e 2, o Mestre todos).
        materiais_data = [
            dict(
                grau="Aprendiz",
                tipo="Instrução",
                titulo="Os símbolos da Câmara de Aprendiz",
                descricao="Leitura introdutória sobre o significado dos símbolos do primeiro grau.",
                conteudo=(
                    "O Aprendiz desbasta a Pedra Bruta: o trabalho sobre si mesmo é a "
                    "primeira e mais longa das obras. Estudo do Malhete, do Cinzel e do "
                    "Avental como instrumentos desse desbaste."
                ),
            ),
            dict(
                grau="Aprendiz",
                tipo="Prancha",
                titulo="Prancha de elevação: o silêncio como método",
                descricao="Trabalho apresentado em sessão sobre a disciplina do silêncio.",
                conteudo="O silêncio do Aprendiz não é ausência de voz, mas presença de escuta.",
            ),
            dict(
                grau="Companheiro",
                tipo="Instrução",
                titulo="A viagem do Companheiro e as Artes Liberais",
                descricao="As sete Artes Liberais e o sentido das viagens do segundo grau.",
                conteudo=(
                    "Gramática, Retórica, Lógica, Aritmética, Geometria, Música e "
                    "Astronomia — o roteiro de formação do Companheiro."
                ),
            ),
            dict(
                grau="Mestre",
                tipo="Ritual",
                titulo="A Lenda de Hiram e o sentido da Exaltação",
                descricao="Material restrito ao terceiro grau.",
                conteudo=(
                    "Estudo da Lenda do Mestre Hiram Abiff e do que ela ensina sobre "
                    "integridade, perda e reconstrução."
                ),
            ),
        ]
        for data in materiais_data:
            db.add(
                MaterialEstudo(
                    loja_id=loja.id,
                    criado_por_id=usuarios[0].id,
                    **data,
                )
            )

        db.commit()
        print(f"Banco populado com sucesso. Senha padrão para todos os usuários: {SENHA_PADRAO}")
        for u in usuarios:
            print(f"  - {u.email} ({u.perfil_acesso})")
    finally:
        db.close()


if __name__ == "__main__":
    seed()
