# Proxmox LXC Manager

LXC Manager is een menu-gestuurd Bash-script voor het beheren en onderhouden van een Proxmox-server.

## Vereisten

- Proxmox VE
- Uitvoering als `root` of via `sudo`
- `curl` wordt indien nodig automatisch geïnstalleerd

## Eerste installatie

Voer op de Proxmox-host het volgende commando uit:

```bash
curl -fsSL https://raw.githubusercontent.com/charlesderidder/lxc-manager/master/install.sh | bash
```

Het installatie­script:

1. Downloadt de nieuwste versie van `lxc-manager.sh`.
2. Controleert of het bestand een geldig Bash-script is.
3. Installeert het als `/usr/local/bin/lxc-manager`.
4. Maakt `/usr/local/bin/update` als snelkoppeling naar het script.
5. Start het script niet automatisch, zodat het installatie­commando veilig wordt afgesloten.

Bestaat `/usr/local/bin/update` al en verwijst het niet naar LXC Manager, dan
stopt de installatie zonder dit bestand te overschrijven.

Het script kan ook worden uitgevoerd vanaf een lokale kopie:

```bash
chmod +x install.sh
sudo ./install.sh
```

## Starten

Na de installatie kan het menu worden gestart met:

```bash
update
```

Ook `lxc-manager` start hetzelfde menu.

CronMaster kan worden geïnstalleerd via **Applicaties installeren**. Het script
beheert zelf geen cronjobs meer; bestaande crontab-vermeldingen blijven staan.
Via **Applicaties ondersteuning > CronMaster** zijn de opgeslagen gegevens te
bekijken en kan het wachtwoord worden gewijzigd. Het nieuwe wachtwoord wordt in
de CronMaster-configuratie en `/root/cronmaster.creds` opgeslagen; daarna wordt
de CronMaster-dienst herstart.

## Bijwerken

Open het hoofdmenu en kies **U) Script bijwerken**. Het script downloadt dan de nieuwste versie en installeert deze op `/usr/local/bin/lxc-manager`.
