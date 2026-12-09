# Broidy 1.0.0 na App Store

Os textos da ficha, para colar no App Store Connect, em inglês (en-US, o
idioma principal) e em português (pt-BR). As capturas saem de
`scripts/store-shots.sh`, em `build/app-store/en-US` e `build/app-store/pt-BR`
(2064 × 2752, o iPad de 13", na ordem em que aparecem).

O build enviado para a revisão é o **1.0.0 (3)**.

## Dados do app

| Campo | Valor |
|---|---|
| Plataforma | iOS (só iPad) |
| Idioma principal | English (U.S.) |
| Localizações | English (U.S.), Portuguese (Brazil) |
| Categoria principal | Graphics & Design (Gráficos e design) |
| Categoria secundária | Lifestyle (Estilo de vida) |
| Preço | Gratuito, sem compras dentro do app |
| Classificação etária | 4+ (todas as respostas do questionário: nenhum / não; o app não tem navegador dentro dele, só abre o GitHub no Safari) |
| Privacidade do app | Data Not Collected (Nenhum dado coletado) |
| Direitos de conteúdo | "Contém conteúdo de terceiros": sim, com os direitos necessários (as fontes e as cartelas de linha, sob as licenças abertas do THIRD-PARTY-NOTICES.md) |
| Identificador de publicidade (IDFA) | Não |
| Criptografia | Já respondido no app (`ITSAppUsesNonExemptEncryption = NO`) |
| Copyright | Campo obrigatório: preencha você (por exemplo, "2026 Broidy contributors") |
| Support URL | https://github.com/monteirohat/broidy-app/issues |
| Marketing URL | https://github.com/monteirohat/broidy-app (opcional) |
| Privacy Policy URL | https://github.com/monteirohat/broidy-app/blob/main/PRIVACY.md (a política abaixo, num `PRIVACY.md` na raiz) |
| Mac e Apple Vision Pro | Sugestão: desmarcar na 1.0.0 (o app não foi testado neles) |
| Login para a revisão | Não é necessário (desmarque "Sign-in required") |
| Contato da revisão | Seu nome, telefone e e-mail: preencha você |
| Lançamento da versão | À sua escolha: automático depois de aprovado, ou manual (você solta quando quiser) |

## Antes de enviar para a revisão

- Os links da ficha (Support URL e Privacy Policy URL) apontam para o
  repositório `broidy-app` no GitHub, e o Baixar formas do app lê o
  catálogo do repositório `broidy`. A equipe da Apple abre esses links e
  usa o app durante a revisão: enquanto os repositórios forem privados, os
  links dão erro 404 e o Baixar formas mostra "Não foi possível carregar as
  formas". Uma política de privacidade que não abre é motivo comum de
  rejeição (diretriz 5.1.1).
- Para distribuir na União Europeia, o App Store Connect pede que você
  declare se é comerciante (trader) pela Lei de Serviços Digitais
  (Business › Digital Services Act). Sem isso o app não sai nos países da UE.
- Em Pricing and Availability: gratuito, e os países onde ele sai.

## English (U.S.)

**Name** (30)

```
Broidy
```

**Subtitle** (30)

```
Draw machine embroidery
```

**Promotional text** (170)

```
Draw with the Apple Pencil and watch each stroke turn into stitches. Sew a fill as sashiko, put a border around anything, and export for your machine.
```

**Description** (4000)

```
Draw embroidery on your iPad. Every stroke of the Apple Pencil becomes stitches as you draw it, ready to sew on your embroidery machine.

Broidy is open source, with a stitch engine of its own. It's free, with no account, no ads and no purchases, and it collects nothing about you: your designs stay on your iPad.

DRAW
• Running and satin stitches with the pencil: a satin's width can follow how hard you press
• Straight lines, satin columns, areas to fill, and paths placed point by point
• A brush, an eraser and scissors

ADD
• Shapes from a gallery of over a hundred, or your own from an SVG or a picture
• More shapes to download from Broidy's catalog, which grows without waiting for an update
• Text in seventeen embroidery fonts: straight, on an arc or along a path
• A photo, sewn by its light and dark
• A border around anything already there, the way a design digitized by hand has one

SEW IT AS
• Run, satin, blanket or manual stitches along a line
• Fill, contour, appliqué, meander, ripple, cross-stitch, tartan or motif over an area, each with its own settings
• Sashiko: a fill sewn in one of ten patterns of Japanese hand stitching (asanoha, uroko, kikko, igeta, sayagata, seigaiha, amime, shippo, yabane and tatewaku)

ARRANGE AND SEE
• Move, resize, turn, flip and reshape what you've drawn
• Layers to hide, lock, copy and delete
• The order it's sewn in, a color block at a time, with threads from the charts of six makers
• The cloth as shapes, thread or stitch lines, with a grid and rulers
• Realistic thread, on a cloth of any color or one of seventeen fabrics: a T-shirt's knit, denim, a towel
• A player that sews your design a stitch at a time, before your machine does

CHECK
• What's likely to go wrong when it's sewn is found as you draw: a design bigger than its hoop, stitches too long or too short, thread piled up, a satin too narrow, letters too small
• A tap on a warning takes you to the layer it's about

WORK WITH AN AGENT
• A built-in MCP server lets an AI agent on your own network draw in your designs: add shapes and text, change stitches, check a design. It's off until you turn it on

KEEP AND EXPORT
• Designs are kept as you work, and are there as you left them the next time
• Machine files: DST, EXP (with or without INF), PES, JEF and VP3
• A picture (PNG), and an SVG that holds the whole design, to open again in Broidy

No Apple Pencil? Turn on Draw with finger in Settings.

In English and Brazilian Portuguese, for iPadOS 18 or later.
```

**Keywords** (100)

```
digitizing,digitizer,stitch,sashiko,satin,applique,cross-stitch,DST,PES,JEF,VP3,sewing,monogram,hoop
```

## Português (Brasil)

**Nome** (30)

```
Broidy
```

**Subtítulo** (30)

```
Desenhe bordados para máquina
```

**Texto promocional** (170)

```
Desenhe com o Apple Pencil e veja cada traço virar pontos. Borde um preenchimento como sashiko, ponha uma borda em volta de tudo e exporte para a sua máquina.
```

**Descrição** (4000)

```
Desenhe bordados no iPad. Cada traço do Apple Pencil vira pontos enquanto você desenha, prontos para bordar na sua máquina.

O Broidy é de código aberto, com um motor de bordado próprio. É gratuito, sem conta, sem anúncios e sem compras, e não coleta nada sobre você: seus bordados ficam no seu iPad.

DESENHE
• Pontos corrido e cetim com o Pencil: a largura do cetim pode seguir a força do traço
• Linhas retas, colunas de cetim, áreas para preencher e caminhos traçados ponto a ponto
• Pincel, borracha e tesoura

ADICIONE
• Formas de uma galeria com mais de cem, ou as suas, de um SVG ou de uma imagem
• Mais formas para baixar do catálogo do Broidy, que cresce sem esperar uma atualização
• Texto em dezessete fontes de bordado: reto, em arco ou ao longo de um caminho
• Uma foto, bordada pelos seus claros e escuros
• Uma borda em volta do que já está desenhado, como têm as matrizes digitalizadas à mão

BORDE COMO
• Corrido, cetim, caseado ou manual ao longo de uma linha
• Preenchimento, contorno, aplicação, meandro, ondulado, ponto cruz, tartan ou motivo numa área, cada um com seus ajustes
• Sashiko: um preenchimento bordado em um de dez padrões do bordado à mão japonês (asanoha, uroko, kikko, igeta, sayagata, seigaiha, amime, shippo, yabane e tatewaku)

ORGANIZE E VEJA
• Mova, redimensione, gire, espelhe e mude a forma do que desenhou
• Camadas para ocultar, travar, copiar e apagar
• A sequência em que é bordado, um bloco de cor por vez, com linhas das cartelas de seis fabricantes
• O tecido como formas, como linha ou como pontos, com grade e réguas
• Linha realista, sobre um tecido de qualquer cor ou um de dezessete tecidos: malha de camiseta, jeans, toalha
• Um player que borda o desenho ponto a ponto, antes da sua máquina

VERIFIQUE
• O que pode dar errado na hora de bordar aparece enquanto você desenha: um bordado maior que o bastidor, pontos longos ou curtos demais, linha acumulada, um cetim estreito demais, letras pequenas demais
• Um toque num aviso leva à camada de que ele trata

TRABALHE COM UM AGENTE
• Um servidor MCP embutido deixa um agente de IA na sua própria rede desenhar nos seus bordados: adicionar formas e texto, mudar os pontos, verificar um bordado. Fica desligado até você ligar

GUARDE E EXPORTE
• Os bordados são guardados enquanto você trabalha, e na próxima vez estão como você deixou
• Arquivos para máquina: DST, EXP (com ou sem INF), PES, JEF e VP3
• Uma imagem (PNG) e um SVG que guarda o bordado inteiro, para abrir de novo no Broidy

Sem Apple Pencil? Ligue Desenhar com o dedo nos Ajustes.

Em português do Brasil e em inglês, para iPadOS 18 ou posterior.
```

**Palavras-chave** (100)

```
bordado,matriz,computadorizado,digitalizar,sashiko,cetim,aplicação,ponto cruz,PES,DST,JEF,costura
```

## Política de privacidade

O App Store Connect pede a URL de uma política de privacidade (para a
loja e para o teste externo no TestFlight). É o [PRIVACY.md](../../PRIVACY.md)
na raiz do repositório, em inglês e em português. Ele diz que o app só vai à
internet no Baixar formas, e que nada do usuário é enviado.

## TestFlight

**Beta App Description** (para o teste externo)

```
Broidy draws embroidery on the iPad: each stroke of the Apple Pencil becomes stitches as it's drawn, by its own engine. It's open source, free and collects no data.
```

**What to Test** (a cada build)

```
Broidy 1.0.0 (3). Please try:
• drawing with the pen, the satin and the shapes
• Get shapes: the arrow at the top of the gallery (Shapes › More shapes…), to download more
• the warning sign in the layers panel, when something's likely to go wrong when sewn
• a fill sewn as sashiko (pick a filled shape, then Sashiko)
• the border tool: hold the Run button, then Border, and tap a shape
• the player, and exporting a machine file to sew
Without an Apple Pencil, turn on Settings › Draw with finger on the start screen.
Feedback: take a screenshot in the app, or Send Beta Feedback from TestFlight.
```

## Notas para a revisão da Apple (App Review)

```
No account or sign-in is needed.

To try it: tap New design, choose a hoop and Create. Draw with the Apple Pencil. Without a pencil, first turn on Settings (the gear on the start screen) › Draw with finger; otherwise a finger moves and zooms the cloth.

The Player button sews the design a stitch at a time; Export makes machine embroidery files (DST, PES, JEF, VP3, EXP), a PNG or an SVG.

Network: the app goes online only for Get shapes (the Shapes tool › More shapes… › the arrow button at the top), which downloads a catalog of shapes, a JSON file, from the project's GitHub repository. Nothing about the user is sent.

The MCP server (the plug button on the start screen) is off by default. When it's turned on, it listens on the local network so that an AI agent on the same network can work on the designs; nothing is sent off the device.

Broidy is open source (MIT License), with a stitch engine of its own.
```
