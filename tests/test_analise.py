"""Testes da análise (bin/parede-rosto): rastreio de rostos, câmera, texto e movimento, com quadros sintéticos.

Rodam sem o modelo YuNet, sem PipeWire e sem tesseract: só a lógica pura. Precisam de numpy e opencv:
    python3 -m unittest discover -s tests -v      (de preferência com o python do venv do instalador)
"""
import importlib.machinery
import importlib.util
import json
import os
import re
import unittest

import numpy as np

CAMINHO = os.path.join(os.path.dirname(__file__), "..", "bin", "parede-rosto")


def carregar():
    """Um módulo novo por teste: o estado (E) vive no módulo."""
    loader = importlib.machinery.SourceFileLoader("parede_rosto", CAMINHO)
    spec = importlib.util.spec_from_loader("parede_rosto", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def vetor(cx, cy, w, h):
    return np.array([cx - w / 2, cy - h / 2, w, h] + [0] * 10, dtype=float)


class Rastreio(unittest.TestCase):
    def rodar(self, cena, n=400):
        m, t, ruins = carregar(), 1000.0, 0
        for k in range(n):
            t += 0.4
            m.atualizar_trilhas(cena(k), t)
            p = m.E["principal"]
            if p is not None and p["v"][0] >= 0.3:  # o personagem do jogo fica no meio do quadro; a câmera, no canto
                ruins += 1
        return ruins, m.E["principal"]

    def setUp(self):
        self.rng = np.random.default_rng(1)

    def cam(self):
        return vetor(0.10 + self.rng.normal(0, 0.002), 0.12 + self.rng.normal(0, 0.002), 0.06, 0.13)

    @staticmethod
    def npc(k):
        return vetor(0.62 + 0.05 * np.sin(k / 9), 0.45 + 0.04 * np.cos(k / 7), 0.16, 0.30)

    def test_personagem_que_aparece_e_some_nunca_vira_a_principal(self):
        ruins, principal = self.rodar(lambda k: [self.cam()] + ([self.npc(k)] if 40 <= k < 90 or 150 <= k < 175 or 250 <= k else []))
        self.assertEqual(ruins, 0)
        self.assertLess(principal["v"][0], 0.3)

    def test_personagem_parado_ao_lado_da_camera_nao_toma_o_lugar(self):
        ruins, _ = self.rodar(lambda k: [self.cam(), vetor(0.62, 0.45, 0.16, 0.30)] if 100 <= k < 175 else [self.cam()])
        self.assertEqual(ruins, 0)

    def test_camera_some_por_4s_so_com_o_personagem_assume_pouco_tempo(self):
        ruins, principal = self.rodar(lambda k: [self.npc(k)] if 100 <= k < 110 else [self.cam()] + ([self.npc(k)] if 250 <= k else []))
        self.assertLessEqual(ruins, 12)  # ~5 s no pior caso, e a câmera volta
        self.assertLess(principal["v"][0], 0.3)

    def test_so_a_camera_vira_principal_depois_de_2s(self):
        m, t = carregar(), 1000.0
        for k in range(4):
            t += 0.4
            m.atualizar_trilhas([self.cam()], t)
        self.assertIsNone(m.E["principal"])  # ainda não provou ficar
        for k in range(8):
            t += 0.4
            m.atualizar_trilhas([self.cam()], t)
        self.assertIsNotNone(m.E["principal"])


class Texto(unittest.TestCase):
    def test_legenda_de_duas_linhas_vira_um_bloco(self):
        m = carregar()
        # (x, y, w, h, conf, letras) numa imagem de 960x540: duas linhas de legenda, a segunda mais curta
        palavras = [(200, 460, 140, 30, 90, 7), (350, 460, 90, 30, 90, 5), (450, 462, 160, 30, 90, 8), (620, 460, 120, 30, 90, 6),
                    (260, 495, 120, 30, 90, 6), (390, 495, 100, 30, 90, 5)]
        blocos = m.blocos_de_texto(palavras, 960, 540)
        self.assertEqual(len(blocos), 1)
        b = blocos[0]
        self.assertAlmostEqual(b["x"], 200 / 960, delta=0.01)
        self.assertGreater(b["w"], 500 / 960 - 0.01)
        self.assertGreater(b["h"], 60 / 540)  # as duas linhas

    def test_ruido_curto_e_descartado(self):
        m = carregar()
        self.assertEqual(m.blocos_de_texto([(100, 100, 40, 20, 90, 3)], 960, 540), [])

    def test_bloco_que_some_fica_por_4s_e_depois_cai(self):
        m = carregar()
        b = {"x": 0.3, "y": 0.85, "w": 0.4, "h": 0.06, "chars": 30}
        m.juntar_texto([dict(b)], 0.62, 1.0, 100.0)
        m.juntar_texto([], 0.62, 1.0, 103.0)  # a legenda piscou
        self.assertEqual(len(m.E["texto"]), 1)
        m.juntar_texto([], 0.62, 1.0, 105.0)
        self.assertEqual(len(m.E["texto"]), 0)

    def test_leitura_da_faixa_nao_apaga_texto_de_fora_dela(self):
        m = carregar()
        m.juntar_texto([{"x": 0.1, "y": 0.1, "w": 0.3, "h": 0.05, "chars": 20}], 0.0, 1.0, 100.0)  # título no alto
        m.juntar_texto([], 0.62, 1.0, 120.0)  # só a faixa de baixo foi relida
        self.assertEqual(len(m.E["texto"]), 1)


class Camera(unittest.TestCase):
    def test_acha_o_retangulo_da_camera_pelas_bordas_que_se_repetem(self):
        m = carregar()
        rng = np.random.default_rng(7)
        H, W = 270, 480
        cam = (12, 14, 150, 104)  # x0, y0, x1, y1: a verdade
        conteudo = rng.integers(40, 200, (cam[3] - cam[1], cam[2] - cam[0]), dtype=np.uint8)  # a câmera: o mesmo desenho sempre
        for _ in range(60):  # o jogo muda a cada quadro; a câmera não
            quadro = rng.integers(0, 30, (H, W), dtype=np.uint8)
            quadro[cam[1]:cam[3], cam[0]:cam[2]] = conteudo
            m.acumular_bordas(quadro)
        face = (62, 36, 38, 44)  # o rosto dentro da câmera
        l, t, r, b = m.achar_camera(*face, W, H)
        for achado, real in zip((l, t, r, b), cam):
            self.assertAlmostEqual(achado, real, delta=14)


    def test_moldura_estatica_do_jogo_longe_da_camera_nao_alarga_o_retangulo(self):
        m = carregar()
        rng = np.random.default_rng(11)
        H, W = 270, 480
        cam = (12, 14, 150, 104)
        conteudo = rng.integers(40, 200, (cam[3] - cam[1], cam[2] - cam[0]), dtype=np.uint8)
        for _ in range(60):
            quadro = rng.integers(0, 30, (H, W), dtype=np.uint8)
            quadro[cam[1]:cam[3], cam[0]:cam[2]] = conteudo
            quadro[10:260, 300:310] = 255  # uma moldura vertical do jogo (ex.: borda de uma TV), parada e forte
            m.acumular_bordas(quadro)
        face = (62, 36, 38, 44)
        l, t, r, b = m.achar_camera(*face, W, H)
        self.assertLessEqual(r - l, 4.4 * face[2] + 1)  # não vai até a moldura
        self.assertLessEqual(b - t, 3.6 * face[3] + 1)

    def test_nos_primeiros_quadros_vale_o_palpite_e_nao_as_bordas(self):
        m = carregar()
        rng = np.random.default_rng(5)
        H, W = 270, 480
        for _ in range(3):  # poucos quadros: as bordas ainda não são confiáveis
            q = rng.integers(0, 30, (H, W), dtype=np.uint8)
            q[10:260, 300:310] = 255
            m.acumular_bordas(q)
        face = (62, 36, 38, 44)
        l, t, r, b = m.achar_camera(*face, W, H)
        self.assertAlmostEqual((r - l) / face[2], 3.0, delta=0.05)  # 1,5 largura de rosto de cada lado do centro do rosto


class Movimento(unittest.TestCase):
    def test_acao_e_onde_se_mexe_sem_a_camera(self):
        m = carregar()
        rng = np.random.default_rng(3)
        H, W = 270, 480
        m.E["cam"] = np.array([0.0, 0.0, 0.3, 0.4])  # a câmera mexe sempre: não conta
        achou = None
        for k in range(20):
            q = np.full((H, W), 20, np.uint8)
            q[0:100, 0:140] = rng.integers(0, 255, (100, 140), dtype=np.uint8)  # câmera barulhenta
            x = 250 + (k % 2) * 12
            q[120:200, x:x + 90] = 220  # algo se mexendo na metade direita
            m.regiao_de_acao(q, 100.0 + k * 0.4)
        achou = m.E["acao"]
        self.assertIsNotNone(achou)
        self.assertGreater(achou[0], 0.45)  # a caixa está na direita, longe da câmera


class Cortes(unittest.TestCase):
    def cena(self, valor):
        return np.full((45, 80), valor, dtype=np.uint8)

    def test_tres_cortes_em_30s_ligam_o_cinema_e_um_minuto_parado_desliga(self):
        m, t = carregar(), 1000.0
        for k in range(4):  # claro, escuro, claro, escuro: três cortes
            t += 2
            m.registrar_cortes(self.cena(220 if k % 2 == 0 else 20), t)
        self.assertTrue(m.E["cinema"])
        for _ in range(40):  # 80 s sem corte
            t += 2
            m.registrar_cortes(self.cena(20), t)
        self.assertFalse(m.E["cinema"])

    def test_cada_corte_incrementa_o_contador_da_cena(self):
        m, t = carregar(), 1000.0
        m.registrar_cortes(self.cena(220), t)
        m.registrar_cortes(self.cena(20), t + 2)
        m.registrar_cortes(self.cena(220), t + 4)
        self.assertEqual(m.E["n_cortes"], 2)

    def test_movimento_normal_nao_e_corte(self):
        m, t = carregar(), 1000.0
        for k in range(60):
            t += 0.4
            m.registrar_cortes(self.cena(100 + (k % 3) * 4), t)
        self.assertFalse(m.E["cinema"])
        self.assertEqual(m.E["cortes"], [])

    def test_corte_esquece_rostos_e_camera(self):
        m = carregar()
        m.E["cam"], m.E["acao"], m.E["principal"] = np.zeros(4), np.zeros(4), {"v": None}
        m.esquecer_plano()
        self.assertIsNone(m.E["cam"])
        self.assertIsNone(m.E["acao"])
        self.assertIsNone(m.E["principal"])


class BarrasPretas(unittest.TestCase):
    def quadro(self, topo=0, base=0, esq=0, dir_=0, H=270, W=480):
        q = (np.random.default_rng(1).random((H, W)) * 200 + 40).astype(np.uint8)
        q[:topo], q[H - base:], q[:, :esq], q[:, W - dir_:] = 0, 0, 0, 0
        return q

    def rodar(self, q, n=20):
        m = carregar()
        for _ in range(n):
            m.achar_video(q)
        return m.E["video"]

    def test_letterbox_vira_o_retangulo_do_vídeo(self):
        v = self.rodar(self.quadro(topo=34, base=34))
        self.assertAlmostEqual(v[1], 34 / 270, places=2)
        self.assertAlmostEqual(v[3], (270 - 68) / 270, places=2)
        self.assertAlmostEqual(v[0], 0, places=2)

    def test_pillarbox_tambem(self):
        v = self.rodar(self.quadro(esq=60, dir_=60))
        self.assertAlmostEqual(v[0], 60 / 480, places=2)
        self.assertAlmostEqual(v[2], 360 / 480, places=2)

    def test_sem_barras_nao_corta(self):
        self.assertIsNone(self.rodar(self.quadro()))

    def test_nos_primeiros_quadros_nao_confia(self):
        self.assertIsNone(self.rodar(self.quadro(topo=34, base=34), n=5))

    def test_fade_para_preto_nao_vira_um_video_minusculo(self):
        m = carregar()
        for _ in range(20):
            m.achar_video(self.quadro(topo=34, base=34))
        antes = m.E["video"].copy()
        for _ in range(200):  # tudo preto por muito tempo
            m.achar_video(self.quadro(topo=270))
        self.assertTrue(np.allclose(m.E["video"], antes))


class Espectro(unittest.TestCase):
    def test_matizes_uniformes_dao_faixas_iguais(self):
        m = carregar()
        faixas = m.bandas_de(np.ones(180) / 180)
        self.assertEqual(len(faixas), 12)
        for ini, larg in faixas:
            self.assertAlmostEqual(larg, 1 / 12, places=3)

    def test_cor_concentrada_leva_todas_as_faixas_para_perto_dela(self):
        m = carregar()
        hist = np.zeros(180)
        hist[100:115] = 1  # só tons de azul-roxo (matiz ~0,55-0,64)
        hist /= hist.sum()
        faixas = m.bandas_de(hist)
        # 80% da divisão segue os pixels e 20% é uniforme: as 12 faixas ficam juntas numa região de ~60° em volta do azul
        # (e não espalhadas pela roda inteira), cada uma com largura útil
        self.assertTrue(all(0.40 <= ini <= 0.75 for ini, _ in faixas))
        self.assertGreaterEqual(sum(1 for ini, _ in faixas if 0.5 <= ini <= 0.66), 6)
        self.assertTrue(all(larg > 0.015 for ini, larg in faixas))
        self.assertLess(max(l for _, l in faixas), 0.1)  # nenhuma faixa engole a roda vazia

    def test_quadro_sem_cor_nao_tem_espectro(self):
        m = carregar()
        m.repartir_espectro(np.full((90, 160, 3), 128, dtype=np.uint8))
        self.assertIsNone(m.E["espectro"])

    def test_quadro_metade_vermelho_metade_azul_reparte_so_entre_os_dois(self):
        m = carregar()
        q = np.zeros((90, 160, 3), dtype=np.uint8)
        q[:, :80] = (0, 0, 220)   # BGR: vermelho
        q[:, 80:] = (220, 0, 0)   # azul
        m.repartir_espectro(q)
        faixas = [[f["i"], f["l"]] for f in m.E["espectro"]]
        self.assertEqual(len(faixas), 12)
        # cada faixa inicia perto do vermelho (0) ou do azul (0,667), ou no vazio entre eles (mistura uniforme), mas há faixas nos dois
        perto = lambda ini, alvo: min(abs(ini - alvo), 1 - abs(ini - alvo)) < 0.06
        self.assertTrue(any(perto(i, 0.0) for i, _ in faixas))
        self.assertTrue(any(perto(i, 0.667) for i, _ in faixas))


class FamiliasFixas(unittest.TestCase):
    def quadro(self):
        q = np.zeros((90, 160, 3), dtype=np.uint8)
        q[10:40, 8:48] = (0, 0, 220)      # vermelho no canto superior esquerdo
        q[55:85, 112:152] = (220, 0, 0)   # azul no canto inferior direito
        return q

    def test_cada_familia_tem_o_mapa_do_lugar_onde_esta(self):
        m = carregar()
        areas, mapas = m.medir_familias(self.quadro())
        self.assertEqual(mapas.shape, (6, 9, 16))
        self.assertGreater(mapas[0][:4, :6].mean(), 10 * mapas[0][5:, 10:].mean() + 1e-6)  # vermelho: em cima à esquerda, nada embaixo à direita
        self.assertGreater(mapas[4][5:, 10:].mean(), 10 * mapas[4][:4, :6].mean() + 1e-6)  # azul: o contrário
        self.assertEqual(float(areas[2]), 0.0)  # sem verde
        self.assertAlmostEqual(float(areas[0]), 30 * 40 / (90 * 160), delta=0.01)

    def test_quadro_sem_cor_nao_mede_nada(self):
        m = carregar()
        self.assertIsNone(m.medir_familias(np.full((90, 160, 3), 128, dtype=np.uint8)))

    def test_so_a_area_do_video_conta(self):
        m = carregar()
        q = np.zeros((90, 160, 3), dtype=np.uint8)
        q[:, :80] = (0, 0, 220)     # a metade esquerda (a moldura da janela, digamos) é vermelha
        q[:, 80:] = (220, 0, 0)     # o vídeo, na metade direita, é azul
        areas, _ = m.medir_familias(q, [0.5, 0.0, 0.5, 1.0])
        self.assertLess(float(areas[0]), 0.01)
        self.assertGreater(float(areas[4]), 0.9)

    def test_a_media_acompanha_a_cena_em_segundos_e_quadro_sem_cor_nao_mexe(self):
        m = carregar()
        a, mp = np.array([0.5, 0, 0, 0, 0, 0.0]), np.zeros((6, 9, 16))
        b = np.array([0.0, 0, 0, 0, 0.5, 0.0])
        m.atualizar_familias((a, mp), 0.0)
        for i in range(1, 41):
            m.atualizar_familias((b, mp), i * 0.5)  # 20 s de outra cena (≈ 6,7 constantes de tempo)
        self.assertLess(float(m.E["fam"]["a"][0]), 0.01)
        self.assertGreater(float(m.E["fam"]["a"][4]), 0.49)
        antes = m.E["fam"]["a"].copy()
        m.atualizar_familias(None, 30.0)
        self.assertTrue(np.array_equal(antes, m.E["fam"]["a"]))

    def test_o_mapa_gravado_e_uma_grade_de_digitos_normalizada(self):
        m = carregar()
        areas, mapas = m.medir_familias(self.quadro())
        m.atualizar_familias((areas, mapas), 0.0)
        g = m.familias_para_gravar()
        self.assertEqual(len(g["mapa"]), 6)
        self.assertTrue(all(len(s) == 16 * 9 and s.isdigit() for s in g["mapa"]))
        self.assertIn("9", g["mapa"][0])        # normalizado pelo máximo da própria família
        self.assertEqual(set(g["mapa"][2]), {"0"})  # família ausente: tudo zero

    def test_a_area_do_video_vem_do_arquivo_do_visualizador_e_lixo_e_ignorado(self):
        import tempfile
        m = carregar()
        m.AREA = os.path.join(tempfile.mkdtemp(), "area.json")
        for conteudo, esperado in (("[0.1, 0.2, 0.5, 0.6]", [0.1, 0.2, 0.5, 0.6]), ("lixo", [0.1, 0.2, 0.5, 0.6]), ("[0, 0, 0.01, 0.01]", [0.1, 0.2, 0.5, 0.6])):
            with open(m.AREA, "w") as f:
                f.write(conteudo)
            os.utime(m.AREA, (m.E["area_m"] + 1, m.E["area_m"] + 1))
            m.ler_area()
            self.assertEqual(m.E["area"], esperado, conteudo)


class MedicaoDeMatiz(unittest.TestCase):
    def setUp(self):
        import tempfile
        self.d = tempfile.mkdtemp()
        self.m = carregar()
        self.m.MEDIR_ARQ, self.m.MEDIR_LOG = os.path.join(self.d, "medir"), os.path.join(self.d, "log.jsonl")
        self.q = np.zeros((90, 160, 3), dtype=np.uint8)
        self.q[:, :80] = (0, 0, 220)  # metade vermelha

    def linhas(self):
        if not os.path.exists(self.m.MEDIR_LOG):
            return []
        with open(self.m.MEDIR_LOG) as f:
            return [json.loads(l) for l in f]

    def test_sem_o_arquivo_gatilho_nao_grava_nada(self):
        self.m.medir_matiz(self.q, 100.0)
        self.assertEqual(self.linhas(), [])

    def test_com_o_gatilho_grava_o_rotulo_e_o_histograma_a_cada_5s(self):
        with open(self.m.MEDIR_ARQ, "w") as f:
            f.write("filme")
        self.m.medir_matiz(self.q, 100.0)
        self.m.medir_matiz(self.q, 102.0)  # cedo demais
        self.m.medir_matiz(self.q, 106.0)
        ls = self.linhas()
        self.assertEqual(len(ls), 2)
        self.assertEqual(ls[0]["rotulo"], "filme")
        self.assertAlmostEqual(ls[0]["cor"], 0.5, places=2)
        self.assertAlmostEqual(sum(ls[0]["h"]), 0.5, places=2)
        self.assertAlmostEqual(ls[0]["h"][0], 0.5, places=2)  # vermelho: caixa de 0-10°


class Oklch(unittest.TestCase):
    def pixel(self, bgr):
        m = carregar()
        c, h = m.oklch(np.array([[bgr]], dtype=np.uint8))
        return float(c[0, 0]), float(h[0, 0]) * 360

    def test_matizes_conhecidos_do_oklch(self):
        for bgr, graus in (((0, 0, 255), 29.2), ((0, 255, 0), 142.5), ((255, 0, 0), 264.1), ((0, 255, 255), 109.8)):  # vermelho, verde, azul, amarelo
            self.assertAlmostEqual(self.pixel(bgr)[1], graus, delta=1.0)

    def test_cinza_nao_tem_croma(self):
        self.assertLess(self.pixel((128, 128, 128))[0], 0.01)

    def test_pixel_quase_preto_com_saturacao_hsv_alta_nao_conta_como_cor(self):
        m = carregar()
        c, _ = self.pixel((0, 0, 8))  # vermelho quase preto: s=1 no HSV (conta como cor no detector antigo), croma OKLCH minúsculo
        self.assertLess(float(m._suave(*m.FAM_CROMA, c)), 0.05)  # a porta de croma o deixa de fora (peso < 5%)

    def test_pele_pastel_pesa_menos_que_vermelho_vivo(self):
        m = carregar()
        pele = np.full((20, 20, 3), (150, 175, 215), dtype=np.uint8)  # BGR de uma pele clara
        vivo = np.full((20, 20, 3), (0, 0, 220), dtype=np.uint8)
        ap, _ = m.medir_familias(np.hstack([pele, vivo]))
        self.assertGreater(ap[0], 0.4)          # só o lado vivo (metade do quadro) é vermelho cheio
        self.assertLess(ap[1], ap[0] * 0.8)     # a pele pastel conta, mas menos que o vermelho vivo

    def test_o_qml_usa_as_mesmas_familias_do_detector(self):
        m = carregar()
        with open(os.path.join(os.path.dirname(__file__), "..", "share", "replicas.qml"), encoding="utf-8") as f:
            qml = f.read()
        for chave, idx in (("famMatiz", 1), ("famMeia", 2)):
            achado = re.search(chave + r": \[([\d,\s]+)\]", qml)
            self.assertIsNotNone(achado, chave)
            self.assertEqual([int(v) for v in achado.group(1).split(",")], [f[idx] for f in m.FAMILIAS], chave)

    def test_a_ordem_padrao_do_qml_e_uma_permutacao_das_6_familias(self):
        with open(os.path.join(os.path.dirname(__file__), "..", "share", "replicas.qml"), encoding="utf-8") as f:
            achado = re.search(r"ordemPadrao: \[([\d,\s]+)\]", f.read())
        self.assertIsNotNone(achado)
        self.assertEqual(sorted(int(v) for v in achado.group(1).split(",")), list(range(6)))


class TamanhosDoEspectro(unittest.TestCase):
    def test_a_contagem_de_tamanhos_e_sempre_2_2_4_4(self):
        m = carregar()
        tam, _ = m.classes_de(np.random.default_rng(3).random(12))
        self.assertEqual(sorted(tam), [0, 0, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3])

    def test_mais_area_colorida_fica_maior(self):
        m = carregar()
        areas = np.zeros(12)
        areas[7], areas[2] = 0.5, 0.3
        tam, _ = m.classes_de(areas)
        self.assertEqual(tam[7], 0)
        self.assertEqual(tam[2], 0)

    def test_diferenca_pequena_nao_troca_o_tamanho(self):
        m = carregar()
        areas = np.linspace(0.12, 0.01, 12)  # a faixa 0 lidera
        _, rank = m.classes_de(areas)
        areas2 = areas.copy()
        areas2[0], areas2[1] = areas[1] * 0.97, areas[0] * 0.97  # a 1 passa a 0 por 3% de diferença
        tam, _ = m.classes_de(areas2, rank)
        self.assertEqual(tam[0], 0)  # a 0 mantém o tamanho (vantagem de quem já liderava)

    def test_area_de_cada_faixa_conta_os_pixels_dela(self):
        m = carregar()
        q = np.zeros((90, 160, 3), dtype=np.uint8)
        q[:, :120] = (0, 0, 220)  # 75% vermelho
        q[:, 120:] = (220, 0, 0)  # 25% azul
        m.repartir_espectro(q)
        self.assertEqual(sorted(f["tam"] for f in m.E["espectro"]), [0, 0, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3])
        self.assertAlmostEqual(float(m.E["areas"].sum()), 1.0, places=2)
        self.assertGreater(float(m.E["areas"].max()), 0.7)


if __name__ == "__main__":
    unittest.main()
