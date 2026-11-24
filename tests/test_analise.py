"""Testes da análise (bin/parede-rosto): rastreio de rostos, câmera, texto e movimento, com quadros sintéticos.

Rodam sem o modelo YuNet, sem PipeWire e sem tesseract: só a lógica pura. Precisam de numpy e opencv:
    python3 -m unittest discover -s tests -v      (de preferência com o python do venv do instalador)
"""
import importlib.machinery
import importlib.util
import os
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


if __name__ == "__main__":
    unittest.main()
