# Guide pas à pas : installer le lab (débutant)

Ce guide donne **l'ordre exact** des étapes pour monter le lab OpenStack, avec à chaque fois : **où** taper la commande, **quoi** taper, et **comment savoir que c'est bon** avant de continuer. Il condense le [README](../README.md) (qui reste la référence, avec les captures d'écran) et intègre tout ce qui a été appris pendant le lab réel.

Règle d'or : **ne passez à l'étape suivante que si le contrôle de l'étape en cours est bon.** Si un contrôle échoue, arrêtez-vous et regardez [`Depannage.md`](Depannage.md).

> **Ce qui est éprouvé.** Les étapes 1 à 9 ont été exécutées sur le lab réel, jusqu'à `bootstrap-servers`, `pull` et `prechecks` (réussi sur les 7 hôtes). **L'étape 10 (`deploy`) n'a pas encore été faite**, faute de RAM : c'est la prochaine vraie épreuve. Les étapes 11 et 12 n'ont donc pas été vérifiées.

## Vue d'ensemble

| Étape | Quoi | Où |
|:-----:|------|----|
| 0 | Vérifier ce qu'il faut avant de commencer | votre PC |
| 1 | Créer la VM de base et installer Rocky Linux 10 | VMware |
| 2 | Préparer la VM de base | `controller01` |
| 3 | Cloner et nommer les 6 machines | VMware + chaque nœud |
| 4 | Préparer les disques et le partage NFS | `storage01`, contrôleurs |
| 5 | Connecter les machines entre elles (SSH) | `controller01` |
| 6 | Installer Kolla-Ansible | `controller01` |
| 7 | Configurer | `controller01` |
| 8 | Préparer les serveurs et les images | `controller01` |
| 9 | Vérifier avant de déployer | `controller01` |
| 10 | **Déployer** | `controller01` |
| 11 | Vérifier que le cloud marche | `controller01` + navigateur |
| 12 | Créer un premier tenant et une VM | `controller01` |

Vous n'avez jamais besoin de taper des commandes sur les 6 machines en même temps : presque tout se fait depuis **`controller01`**, qui pilote les autres.

---

## Étape 0 — Avant de commencer

**Matériel : c'est la RAM qui décide.**

| Machine | RAM minimale réaliste (estimation, à ajuster) |
|---------|-----------------------------------------------|
| `controller01`, `02`, `03` | 8 Go chacune (5–6 Go ne passe qu'en allégeant les services, voir plus bas) |
| `compute01` | 4 Go (6–8 Go pour faire tourner de vraies VMs) |
| `network01` | 3 Go |
| `storage01` | 3 Go |
| **Total** | **environ 30 à 36 Go**, plus 4 à 6 Go pour votre PC |

Avec **32 Go sur le PC**, ça ne tient pas sans compromis. Le lab s'est arrêté à 3,8 Go par contrôleur, trop peu. **Il est préférable d'attendre la tour** plutôt que de forcer : un déploiement qui échoue par manque de mémoire fait perdre plus de temps qu'il n'en gagne.

**Autres prérequis :**
- [ ] VMware Workstation installé, virtualisation activée dans le BIOS du PC (VT-x/AMD-V)
- [ ] Environ 250 Go de disque libre (disques « thin », ils grossissent à l'usage)
- [ ] ISO Rocky Linux 10.2 minimal : https://rockylinux.org/download
- [ ] Un sous-réseau avec **7 adresses fixes libres** : 6 machines + 1 adresse pour la VIP. Ce guide utilise `172.20.10.0/28` : machines `.3`, `.6`, `.7`, `.8`, `.9`, `.10`, VIP `.14`, passerelle `.1`
- [ ] Les mots de passe notés dans un endroit sûr

---

## Étape 1 — Créer la VM de base (VMware)

Détails et captures : [README, étapes 1 et 2](../README.md#étape-1--création-de-la-vm-de-base).

1. Créez une VM : 4 vCPU, la RAM voulue, disque 60 Go (type « Thin Provision »), **2 cartes réseau en mode Bridged** (`ens160` pour la gestion, `ens192` pour le réseau externe).
2. Installez Rocky Linux 10.2 minimal. Créez l'utilisateur **`kolla`**.
3. Pendant l'installation : `ens160` en DHCP pour l'instant, `ens192` **sans aucune adresse IPv4**.

**Contrôle :** la VM démarre et vous pouvez vous connecter en tant que `kolla`.

---

## Étape 2 — Préparer la VM de base (avant clonage)

À faire **une seule fois**, sur cette VM, en tant que `kolla`. Tout ce qui est fait ici sera copié dans les 5 autres machines.

```bash
sudo dnf update -y
sudo dnf install -y tar gzip unzip openssl

# Donner à kolla les droits sudo sans mot de passe (obligatoire pour Ansible)
sudo usermod -aG wheel kolla
sudo sed -i \
  -e 's/^\s*%wheel\s*ALL=(ALL)\s*ALL\s*$/# &/' \
  -e 's/^\s*#\s*%wheel\s*ALL=(ALL)\s*NOPASSWD:\s*ALL\s*$/%wheel ALL=(ALL) NOPASSWD: ALL/' \
  /etc/sudoers
sudo visudo -c
```

**Contrôle :**
- [ ] `sudo visudo -c` répond `parsed OK`
- [ ] `ip -br -4 addr show` : `ens160` a une adresse, `ens192` n'en a **aucune**
- [ ] `sudo -n true && echo OK` affiche `OK` (sudo sans mot de passe)

Éteignez la VM (`sudo poweroff`).

---

## Étape 3 — Cloner et nommer les 6 machines

Détails : [README, étape 4](../README.md#étape-4--clonage-et-personnalisation-des-nœuds).

1. Dans VMware, faites un **clone complet** (indépendant) de la VM de base, 5 fois. Les 6 machines sont :

| Nom | IP | Rôle |
|-----|----|------|
| `controller01` | 172.20.10.3 | Contrôleur + machine de déploiement |
| `controller02` | 172.20.10.6 | Contrôleur |
| `controller03` | 172.20.10.7 | Contrôleur |
| `compute01` | 172.20.10.8 | Calcul (fait tourner les VMs) |
| `network01` | 172.20.10.9 | Réseau |
| `storage01` | 172.20.10.10 | Stockage |

2. Sur `compute01` : activez la **virtualisation imbriquée** dans les paramètres du processeur de la VM.
3. Sur `storage01` : ajoutez **un disque virtuel de 20 Go** (il servira à Cinder).
4. Démarrez les 6 machines et, **sur chacune**, tapez (en changeant le nom et l'IP) :

```bash
sudo hostnamectl set-hostname controller02          # le nom de CETTE machine

# Une identité unique par clone
sudo rm -f /etc/machine-id /var/lib/dbus/machine-id
sudo systemd-machine-id-setup
sudo rm -f /etc/ssh/ssh_host_*
sudo ssh-keygen -A
sudo systemctl restart sshd

# IP fixe (remplacez .6 par l'IP de CETTE machine)
sudo nmcli con mod ens160 ipv4.addresses 172.20.10.6/28
sudo nmcli con mod ens160 ipv4.gateway 172.20.10.1
sudo nmcli con mod ens160 ipv4.dns '8.8.8.8 1.1.1.1'
sudo nmcli con mod ens160 ipv4.method manual
sudo nmcli con down ens160 && sudo nmcli con up ens160
```

5. Sur **`controller01` seulement**, ajoutez les noms dans `/etc/hosts` :

```bash
sudo tee -a /etc/hosts >/dev/null <<'EOF'
172.20.10.3   controller01
172.20.10.6   controller02
172.20.10.7   controller03
172.20.10.8   compute01
172.20.10.9   network01
172.20.10.10  storage01
EOF
```

**Contrôle (depuis `controller01`) :**
```bash
for h in controller01 controller02 controller03 compute01 network01 storage01; do
  ping -c 1 $h >/dev/null && echo "$h : OK" || echo "$h : ÉCHEC"
done
```
- [ ] Les 6 répondent `OK`
- [ ] Sur chaque machine : `nmcli -g ipv4.method con show ens160` affiche `manual`
- [ ] `cat /etc/machine-id` est **différent** sur chaque machine

---

## Étape 4 — Disque Cinder et partage NFS pour Glance

Détails : [README, étapes 5 et 6](../README.md#étape-5--configuration-spécifique-par-rôle).

**4.1 — Sur `storage01` : préparer le disque de 20 Go**

```bash
lsblk                      # repérez le disque vide de 20 Go (ex. nvme0n2 ou sdb)
sudo pvcreate /dev/nvme0n2 # ADAPTEZ le nom du disque !
sudo vgcreate cinder-volumes /dev/nvme0n2
sudo vgs                   # doit lister cinder-volumes
```

> ⚠️ Vérifiez bien le nom avec `lsblk` : `pvcreate` efface le disque désigné.

**4.2 — Sur `storage01` : le serveur NFS**

```bash
sudo dnf install -y nfs-utils
sudo mkdir -p /srv/nfs/glance && sudo chmod 755 /srv/nfs/glance
echo "/srv/nfs/glance 172.20.10.0/28(rw,sync,no_subtree_check,no_root_squash)" | sudo tee -a /etc/exports
sudo systemctl enable --now nfs-server
sudo exportfs -ra && sudo exportfs -v
sudo firewall-cmd --permanent --add-service=nfs --add-service=rpc-bind --add-service=mountd
sudo firewall-cmd --reload
```

**4.3 — Sur les 3 contrôleurs : monter le partage** (même commandes sur chacun)

```bash
sudo dnf install -y nfs-utils
sudo mkdir -p /mnt/glance
showmount -e 172.20.10.10            # doit lister /srv/nfs/glance
echo "172.20.10.10:/srv/nfs/glance /mnt/glance nfs defaults,_netdev 0 0" | sudo tee -a /etc/fstab
sudo mount -a
df -h /mnt/glance                    # doit montrer 172.20.10.10:/srv/nfs/glance

sudo setsebool -P virt_use_nfs on    # SELinux : autorise les conteneurs à écrire sur NFS
getsebool virt_use_nfs               # attendu : virt_use_nfs --> on
```

> ⚠️ L'adresse du serveur NFS est celle de **`storage01`** (`172.20.10.10`), pas d'un autre nœud. Une erreur ici a déjà eu lieu, voir [`Depannage.md`](Depannage.md#montage-nfs-glance).

**Contrôle :**
```bash
sudo touch /mnt/glance/test-partage      # sur controller01
ls -la /mnt/glance/test-partage          # sur controller02 ET controller03 : le fichier doit apparaître
sudo rm /mnt/glance/test-partage         # nettoyage
```
- [ ] Le fichier est visible depuis les 3 contrôleurs (sinon **ne déployez pas**)

---

## Étape 5 — Connecter les machines (SSH sans mot de passe)

Sur **`controller01`**, en tant que `kolla` :

```bash
ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa
for h in controller01 controller02 controller03 compute01 network01 storage01; do
  ssh-copy-id kolla@$h          # demande le mot de passe de kolla, une fois par machine
done
```

**Contrôle :**
```bash
for h in controller01 controller02 controller03 compute01 network01 storage01; do
  ssh -o BatchMode=yes kolla@$h "echo '$h : OK'" || echo "$h : ÉCHEC"
done
```
- [ ] Les 6 répondent `OK` **sans** demander de mot de passe

---

## Étape 6 — Installer Kolla-Ansible

Sur **`controller01`**, en tant que `kolla`. Détails : [README, étape 8](../README.md#étape-8--installation-de-kolla-ansible).

```bash
sudo dnf install -y git python3-devel libffi-devel gcc openssl-devel python3-libselinux
# Si dnf répond "nothing provides openssl-libs" :
#   sudo dnf clean all && sudo dnf makecache && sudo dnf update -y   (puis relancez la ligne du dessus)

python3 -m venv ~/kolla-ansible
source ~/kolla-ansible/bin/activate         # à refaire à CHAQUE nouvelle session
pip install --upgrade pip
pip install 'ansible-core>=2.19,<2.21'

cat > ~/ansible.cfg << 'EOF'
[defaults]
host_key_checking = False
pipelining        = True
forks             = 100
EOF

pip install git+https://opendev.org/openstack/kolla-ansible@stable/2026.1

sudo mkdir -p /etc/kolla && sudo chown $USER:$USER /etc/kolla
cp -r $VIRTUAL_ENV/share/kolla-ansible/etc_examples/kolla/* /etc/kolla/
kolla-ansible install-deps
```

**Contrôle :**
- [ ] `kolla-ansible --version` et `ansible --version` répondent
- [ ] `/etc/kolla/globals.yml` et `/etc/kolla/passwords.yml` existent

> **Astuce :** si vous voyez `kolla-ansible: command not found`, vous avez oublié `source ~/kolla-ansible/bin/activate`. Le début de la ligne de commande doit afficher `(kolla-ansible)`.

---

## Étape 7 — Configurer

Sur **`controller01`**, environnement virtuel activé.

```bash
git clone https://github.com/Louis-2b/Acceta-Kolla-Ansible-HA.git ~/Acceta-Kolla-Ansible-HA
cp ~/Acceta-Kolla-Ansible-HA/Config/globals.yml /etc/kolla/globals.yml
kolla-genpwd                                              # génère les mots de passe
~/Acceta-Kolla-Ansible-HA/Scripts/build-inventory.sh ~/multinode   # génère l'inventaire
```

**Ouvrez `/etc/kolla/globals.yml`** (`nano /etc/kolla/globals.yml`) et vérifiez que ces valeurs correspondent à **votre** réseau :
`kolla_internal_vip_address` (`172.20.10.14`), `kolla_external_fqdn` (`openstack.tubie.lan`), `network_interface` (`ens160`), `neutron_external_interface` (`ens192`).

**Alléger si la RAM est juste** (moins de 8 Go par contrôleur) : mettez `"no"` à `enable_prometheus`, `enable_grafana`, `enable_barbican`, `enable_magnum`, `enable_designate`.

Ajoutez la VIP dans `/etc/hosts` des 6 machines :
```bash
for h in controller01 controller02 controller03 network01 compute01 storage01; do
  ssh kolla@$h "grep -q 'openstack.tubie.lan' /etc/hosts || echo '172.20.10.14   openstack.tubie.lan' | sudo tee -a /etc/hosts >/dev/null"
done
```

**Contrôle :**
```bash
ansible-inventory -i ~/multinode --graph loadbalancer      # controller01, 02, 03
ansible-inventory -i ~/multinode --graph mariadb           # controller01, 02, 03
ansible-inventory -i ~/multinode --graph cinder-volume-lvm # storage01
grep -E '^kolla_enable_tls_(internal|external)' /etc/kolla/globals.yml   # les deux à "yes"
```
- [ ] Les 3 graphes montrent les bonnes machines
- [ ] Les deux lignes TLS sont à `"yes"` (**les deux obligatoires** avec une VIP unique)
- [ ] `passwords.yml` rempli ; **sauvegardez-le hors des machines** (jamais dans GitHub)

Le message `Invalid characters were found in group names` est normal.

---

## Étape 8 — Préparer les serveurs et les images

Sur **`controller01`**. Génération des certificats TLS, installation de Docker sur les 6 machines, téléchargement des images :

```bash
kolla-ansible certificates -i ~/multinode
ls /etc/kolla/certificates /etc/kolla/certificates/ca    # haproxy.pem, haproxy-internal.pem, ca/root.crt

kolla-ansible bootstrap-servers -i ~/multinode
kolla-ansible pull -i ~/multinode
```

**Contrôle :**
- [ ] Les 3 commandes se terminent avec `failed=0` et `unreachable=0` pour chaque machine
- [ ] `ls /etc/kolla/certificates` montre **`haproxy.pem` et `haproxy-internal.pem`**

Si `pull` affiche `unreachable` sur un nœud : vérifiez qu'il répond (`ping`, `ssh`), puis **relancez simplement `pull`** (il reprend où il s'est arrêté). Le `pull` peut durer longtemps : lancez-le dans `tmux` (`sudo dnf install -y tmux`, puis `tmux`).

---

## Étape 9 — Vérifier avant de déployer

Sur **`controller01`** :

```bash
kolla-ansible prechecks -i ~/multinode --use-test-images
```

Il doit se terminer par un `PLAY RECAP` avec `failed=0` partout. Les erreurs déjà rencontrées et leurs solutions : [`Depannage.md`](Depannage.md#précheck--erreurs-rencontrées).

Avant de déployer, **vérifiez la RAM** de chaque machine :
```bash
for h in controller01 controller02 controller03 compute01 network01 storage01; do
  echo -n "$h : "; ssh kolla@$h "free -h | awk '/Mem:/{print \$2, \"total,\", \$7, \"disponible\"}'"
done
```
- [ ] Les contrôleurs ont au moins 5 à 6 Go (8 Go idéal), `network01` et `storage01` au moins 3 Go, `compute01` au moins 4 Go
- [ ] `prechecks` : `failed=0` partout
- [ ] Sauvegarde de `/etc/kolla` faite hors des machines

**Sauvegardez l'état des VMs** (instantané VMware) avant l'étape suivante : vous pourrez revenir en arrière si le déploiement échoue.

---

## Étape 10 — Déployer

Sur **`controller01`**, dans `tmux` pour qu'une coupure ne l'interrompe pas :

```bash
tmux new -s deploy
source ~/kolla-ansible/bin/activate
kolla-ansible deploy -i ~/multinode --use-test-images
```

Il dure **30 à 60 minutes ou plus**. Pour revenir à la session après une coupure : `tmux attach -t deploy`.

Si une erreur survient, copiez le bloc `fatal:` complet et le `PLAY RECAP`. Le déploiement est **relançable** : relancez la même commande après correction, il reprend.

**Contrôle :** `PLAY RECAP` avec `failed=0` partout.

---

## Étape 11 — Vérifier que le cloud marche

```bash
kolla-ansible post-deploy
pip install python-openstackclient -c https://releases.openstack.org/constraints/upper/2026.1
source /etc/kolla/admin-openrc.sh

openstack service list
openstack compute service list
openstack network agent list
openstack volume service list
```

**Contrôle :**
- [ ] Tous les services sont `up` / `enabled` ; `cinder-volume` apparaît sur `storage01`
- [ ] Un `cinder-volume` en `down` sur un contrôleur est un problème connu, voir [`Depannage.md`](Depannage.md#cinder--groupes-et-contrôle)
- [ ] Horizon s'ouvre : `https://openstack.tubie.lan` (ajoutez la ligne de la VIP dans le fichier `hosts` de votre PC ; le navigateur affichera un avertissement tant que `/etc/kolla/certificates/ca/root.crt` n'est pas importé)
- [ ] Identifiants : `admin` et le mot de passe : `grep keystone_admin_password /etc/kolla/passwords.yml`

---

## Étape 12 — Un premier tenant et une première VM

Suivez [`Tenants.md`](Tenants.md) : réseau externe `public`, flavors, une image, un projet d'essai avec un utilisateur `member` et des quotas, puis une VM avec une adresse flottante.

**Contrôle final du lab :**
- [ ] Une VM démarre et répond au `ping` et au SSH depuis votre PC
- [ ] Vous arrêtez **un** contrôleur (`sudo poweroff`) : `openstack server list` répond encore, et la VIP est reprise par un autre contrôleur (tests complets : [`HA-Roadmap.md`](HA-Roadmap.md#4-tests-de-panne-à-faire-avant-daccueillir-des-tenants)). Ne coupez **jamais deux** contrôleurs en même temps.

Quand ce contrôle est bon, **le lab est terminé** et vous pouvez préparer la production avec [`Production.md`](Production.md).

---

## Où en êtes-vous ?

D'après nos échanges, le lab est **à l'étape 9 réussie** (`prechecks` passé). La suite est l'étape 10 dès que la RAM est suffisante. Dans votre `/etc/kolla/globals.yml`, vérifiez aussi `kolla_enable_tls_external: "yes"`, `cinder_cluster_skip_precheck: true` et la suppression de `enable_swift` / `enable_designate_backend_bind9` (ces deux lignes sont sans effet).
