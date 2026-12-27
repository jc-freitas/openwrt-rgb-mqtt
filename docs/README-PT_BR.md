# OpenWrt RGB MQTT Bridge

[🇺🇸 English](../README.md) | 🇧🇷 Português (BR)

![Status](https://img.shields.io/badge/status-active-success)
![License](https://img.shields.io/badge/license-MIT-green)

![OpenWrt](https://img.shields.io/badge/OpenWrt-router-00B5E2?logo=openwrt&logoColor=white)
![Home Assistant](https://img.shields.io/badge/Home%20Assistant-automation-18BCF2?logo=homeassistant&logoColor=white)
![MQTT](https://img.shields.io/badge/MQTT-integration-660066?logo=mqtt&logoColor=white)

Serviço nativo e leve para OpenWrt que disponibiliza um LED RGB de status compatível como luz MQTT no Home Assistant. Oferece controle de cor, brilho, liga/desliga, descoberta MQTT, disponibilidade e restauração de estado. Executa sob procd e não precisa de contêineres.

## Requisitos

- Roteador OpenWrt com interface sysfs multicolor de LED Linux gravável.
- Broker MQTT e integração MQTT do Home Assistant com descoberta habilitada.
- `mosquitto_pub`, `mosquitto_sub`, `jsonfilter` e utilitários padrão do OpenWrt.

O caminho padrão é `/sys/class/leds/rgb:status`. O serviço espera `red green blue` em `multi_index` e brilho de 0 a 255. Consulte os dispositivos com `ls /sys/class/leds` e examine `multi_index`, `multi_intensity` e `max_brightness` antes da instalação. Interfaces ou faixas diferentes ainda não são suportadas.

**Suporte de hardware**

A implementação original foi testada no Acer Predator Connect W6x. O [patch de suporte do W6x no OpenWrt](https://lists.infradead.org/pipermail/lede-commits/2025-August/026748.html) documenta o caminho `rgb:status`, a ordem GRB e a faixa de brilho de 0 a 255. A configuração de exemplo segue esse modelo.

Outros roteadores ainda não foram validados. A [interface multicolor do Linux](https://www.kernel.org/doc/html/latest/leds/leds-class-multicolor.html) é compartilhada por drivers, mas nomes, ordem dos canais e faixas podem variar. O serviço exige arquivos `trigger`, `multi_intensity` e `brightness` graváveis. A opção `CHANNEL_ORDER` permite selecionar a ordem física RGB ou GRB. Atender a esses requisitos permite testar o dispositivo, sem garantir compatibilidade.

## Instalação

1. Instale os clientes MQTT e verifique se `jsonfilter` está disponível. Em versões com apk, execute `apk update && apk add mosquitto-client-ssl`. Em versões com opkg, execute `opkg update && opkg install mosquitto-client-ssl`. Instale `jsonfilter` com o mesmo gerenciador se necessário. A disponibilidade depende da versão e dos repositórios habilitados.
2. Crie uma conta dedicada no broker. Permita a assinatura dos tópicos de comando e status do Home Assistant e a publicação nos tópicos de descoberta, estado e disponibilidade descritos abaixo. Configure também as permissões do Home Assistant.
3. Copie os arquivos da estação de trabalho para o roteador. Substitua `ROUTER_HOST` pelo endereço do roteador e use uma conta SSH administrativa.

   ```sh
   scp bridge.sh root@ROUTER_HOST:/tmp/router-rgb
   scp router-rgb.init root@ROUTER_HOST:/tmp/router-rgb.init
   scp config.example root@ROUTER_HOST:/tmp/router-rgb.config
   ```

4. No roteador, instale os arquivos. Edite a configuração antes de iniciar o serviço.

   ```sh
   mkdir -p /etc/router-rgb
   cp /tmp/router-rgb /usr/sbin/router-rgb
   cp /tmp/router-rgb.init /etc/init.d/router-rgb
   cp /tmp/router-rgb.config /etc/router-rgb/config
   chmod 755 /usr/sbin/router-rgb /etc/init.d/router-rgb
   chmod 600 /etc/router-rgb/config
   rm /tmp/router-rgb.config
   vi /etc/router-rgb/config
   /etc/init.d/router-rgb enable
   /etc/init.d/router-rgb start
   ```

   Verifique com `/etc/init.d/router-rgb status` e `logread -e router-rgb`. O Home Assistant deve descobrir um dispositivo **OpenWrt Router** com uma luz **RGB**.

## Configuração

O arquivo de configuração é carregado pelo `/bin/sh`. Use aspas adequadas para valores especiais, principalmente senhas, e mantenha o arquivo sob propriedade de root com permissão 600. Nunca envie a configuração real ao Git.

| Variável | Finalidade |
| --- | --- |
| `MQTT_HOST`, `MQTT_PORT` | Host do broker e porta, com padrão 1883. |
| `MQTT_USERNAME`, `MQTT_PASSWORD` | Credenciais dedicadas do broker, ambas obrigatórias. |
| `MQTT_CAFILE` | Caminho opcional para um certificado de CA confiável. Configure a porta TLS do broker, geralmente 8883. |
| `MQTT_BASE` | Prefixo dos tópicos, padrão `openwrt/router/rgb`. Use letras, números, sublinhados, hífens e barras. |
| `UNIQUE_ID` | Identificador de descoberta e cliente MQTT, padrão `openwrt_router_rgb`. Use letras, números, sublinhados ou hífens. |
| `RGB_LED` | Diretório sysfs do LED, padrão `/sys/class/leds/rgb:status`. |
| `CHANNEL_ORDER` | Ordem física dos canais, `rgb` ou `grb`. O exemplo usa `grb`. Confira no seu hardware. |
| `STATE_FILE` | Caminho do estado persistente, padrão `/etc/router-rgb/state.json`. O diretório pai deve existir e permitir escrita. |

Use valores distintos de `MQTT_BASE` e `UNIQUE_ID` para cada roteador. As credenciais MQTT são passadas como argumentos aos processos e podem ficar visíveis a usuários locais privilegiados. Prefira TLS com CA confiável e uma conta de permissões restritas. Sem `MQTT_CAFILE`, a conexão usa texto claro.

## Arquitetura

```text
Home Assistant <--> Broker MQTT <--> Bridge OpenWrt (procd)
                                          |
                                          v
                                     LED Linux sysfs
```

A bridge publica mensagens retidas de descoberta, estado e disponibilidade. Assina comandos e a mensagem de inicialização do Home Assistant, valida canais RGB e brilho, desativa o trigger do LED antes de escrever no sysfs e informa o estado resultante. Lê o sysfs periodicamente para refletir alterações externas e republica descoberta e disponibilidade. Uma mensagem de última vontade retida sinaliza desconexões inesperadas. Comandos aceitos são salvos no arquivo de estado e restaurados na inicialização. Verificações periódicas não gravam o estado.

Com a configuração de exemplo, os tópicos são

| Tópico | Direção | Finalidade |
| --- | --- | --- |
| `homeassistant/light/openwrt_router_rgb/config` | Publicação | Descoberta da luz MQTT |
| `openwrt/router/rgb/set` | Assinatura | Comandos JSON |
| `openwrt/router/rgb/state` | Publicação | Estado real do LED |
| `openwrt/router/rgb/availability` | Publicação | `online` ou `offline` |
| `homeassistant/status` | Assinatura | Redescoberta ao iniciar o Home Assistant |

A bridge controla apenas o LED selecionado. Outros serviços que escrevem no mesmo LED podem gerar conflitos. Efeitos e transições ainda não são implementados.

## Exemplos

Publique uma cor azul com brilho baixo usando um cliente Mosquitto. Informe as opções de autenticação e TLS exigidas pelo broker.

```sh
mosquitto_pub -h BROKER_HOST -q 1 -t openwrt/router/rgb/set \
  -m '{"state":"ON","brightness":32,"color":{"r":0,"g":0,"b":255}}'
mosquitto_pub -h BROKER_HOST -q 1 -t openwrt/router/rgb/set -m '{"state":"OFF"}'
mosquitto_pub -h BROKER_HOST -q 1 -t openwrt/router/rgb/set -m '{"state":"ON"}'
```

O Home Assistant pode controlar a luz pela interface ou pela ação `light.turn_on` com `rgb_color` e `brightness`. O brilho e cada canal RGB variam de 0 a 255.

## Desenvolvimento

Execute os testes locais com Python 3 e um shell POSIX.

```sh
sh -n bridge.sh
sh -n router-rgb.init
python3 -m unittest discover -s tests -v
```

Os testes unitários simulam sysfs e `jsonfilter` para verificar o mapeamento dos canais, a validação e o estado.

O teste opcional de ponta a ponta usa um broker Mosquitto local, BusyBox, clientes Mosquitto e jq. Execute em ambiente isolado com a porta 18883 disponível.

```sh
busybox sh tests/smoke.sh
```

Defina `SMOKE_MQTT_PORT` para selecionar outra porta. O teste verifica descoberta, comandos, disponibilidade e restauração após reinício usando sysfs simulado e um substituto de `jsonfilter` baseado em jq. O hardware OpenWrt real e a implementação de `jsonfilter` do OpenWrt ainda precisam de verificação no dispositivo.

## Remoção

Execute `/etc/init.d/router-rgb stop` e `/etc/init.d/router-rgb disable` para liberar o controle. Restaure a configuração normal de LEDs do roteador se necessário. Para remover a entidade do Home Assistant, apague a mensagem retida de descoberta no broker e remova os arquivos instalados e o estado se desejar. O tópico do exemplo pode ser limpo com `mosquitto_pub -h BROKER_HOST -q 1 -r -n -t homeassistant/light/openwrt_router_rgb/config`.

## Licença

MIT. Consulte [LICENSE](../LICENSE).
