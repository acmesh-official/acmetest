#!/usr/bin/env sh

STAGE=1

lezip="https://github.com/acmesh-official/acme.sh/archive"
legit="https://github.com/acmesh-official/acme.sh.git"

PROJECT="https://github.com/acmesh-official/acmetest"

NGROK_WIKI="https://github.com/acmesh-official/acmetest"


DEFAULT_HOME="$HOME/.acme.sh"

PROJECT_ENTRY="acme.sh"
FILE_NAME="letest.sh"


ENV_FILE="./loadenv.sh"
if [ -f "$ENV_FILE" ]; then
  . "$ENV_FILE"
fi


BEGIN_CERT="-----BEGIN CERTIFICATE-----"
END_CERT="-----END CERTIFICATE-----"

if [ -z "$CA" ]; then
  CA="(STAGING)"
fi

if [ -z "$CA_ECDSA" ]; then
  CA_ECDSA="(STAGING)"
fi

if [ -z "$TEST_ACME_Server" ]; then
  export TEST_ACME_Server="letsencrypt_test"
fi


if [ "$TEST_CA" ]; then
  CA="$TEST_CA"
  CA_ECDSA="$TEST_CA"
fi

#TEST_CA=none: skip the issuer check of _assertcert, for a CA whose
#certificates have no issuer CN (the DigiCert MTC sandbox).
if [ "$TEST_CA" = "none" ]; then
  CA=""
  CA_ECDSA=""
fi


ECC_SEP="_"
ECC_SUFFIX="${ECC_SEP}ecc"


_isIPv4() {
  for seg in $(echo "$1" | tr '.' ' '); do
    if [ "$(echo "$seg" | tr -d [0-9])" ]; then
      #not all number
      return 1
    fi
    if [ $seg -ge 0 ] && [ $seg -lt 256 ]; then
      continue
    fi
    return 1
  done
  return 0
}

#ip6
_isIPv6() {
  _contains "$1" ":"
}

#ip
_isIP() {
  _isIPv4 "$1" || _isIPv6 "$1"
}


_startswith(){
  _str="$1"
  _sub="$2"
  echo "$_str" | grep -- "^$_sub" >/dev/null 2>&1
}

if [ -z "$LOG_FILE" ] ; then
  LOG_FILE="letest.log"
else
  if ! _startswith "$LOG_FILE" "/" ; then
    LOG_FILE="$(pwd)/$LOG_FILE"
    export LOG_FILE
  fi  
fi

export LOG_FILE

if [ -z "$LOG_LEVEL" ] ; then
  LOG_LEVEL=2
fi

export LOG_LEVEL


#we need color in travis
if [ "$TRAVIS" = "true" ] || [ "$GITHUB_REF" ]; then
  export ACME_FORCE_COLOR=1
elif [ "$CI" = "1" ]; then
  #In our cron testing server
  export ACME_NO_COLOR=1  
fi


__INTERACTIVE=""
if [ -t 1 ]; then
  __INTERACTIVE="1"
fi


__green() {
  if [ "${__INTERACTIVE}${ACME_NO_COLOR:-0}" = "10" -o "${ACME_FORCE_COLOR}" = "1" ]; then
    printf '\033[1;31;32m%b\033[0m' "$1"
    return
  fi
  printf -- "%b" "$1"
}

__red() {
  if [ "${__INTERACTIVE}${ACME_NO_COLOR:-0}" = "10" -o "${ACME_FORCE_COLOR}" = "1" ]; then
    printf '\033[1;31;40m%b\033[0m' "$1"
    return
  fi
  printf -- "%b" "$1"
}

__ok() {
  __green " [PASS]"
  printf "\n"
}


__fail() {
  __red " [FAIL] $1" >&2
  printf "\n" >&2
  return 1
}

_head_n() {
  head -n "$1"
}

_dlgVersions() {

  if _exists openssl ; then
    openssl version
  fi

  if _exists curl ; then
    curl -V
  fi

  if _exists wget ; then
    wget -V
  fi
}

_date_u () {
  date -u +"%a, %d %b %Y %T %Z"
}

#a + b
_math() {
  _m_opts="$@"
  printf "%s" "$(($_m_opts))"
}

_log() {
  if [ "$LOG_FILE" ] ; then
    echo "$@" >> "$LOG_FILE"
  fi
}

_info() {
  if [ -z "$2" ] ; then
    echo "$1"
    _log "$1"
  else
    echo "$1"="'$2'"
    _log "$1"="'$2'"
  fi
}

_err() {
  __red "$(_info "$@")\n" >&2
  return 1
}

_debug() {
  if [ -z "$DEBUG" ] ; then
    return
  fi
  _info "$@" >&2
  return 0
}

_exists() {
  cmd="$1"
  if [ -z "$cmd" ] ; then
    _err "Usage: _exists cmd"
    return 1
  fi
  command -v $cmd >/dev/null 2>&1
  ret="$?"
  _debug "$cmd exists=$ret"
  return $ret
}

_contains() {
  _str="$1"
  _sub="$2"
  echo "$_str" | grep -- "$_sub" >/dev/null 2>&1
}

_mktemp() {
  if _exists mktemp; then
    if mktemp 2>/dev/null; then
      return 0
    elif _contains "$(mktemp 2>&1)" "-t prefix" && mktemp -t "$PROJECT_NAME" 2>/dev/null; then
      #for Mac osx
      return 0
    fi
  fi
  if [ -d "/tmp" ]; then
    echo "/tmp/${PROJECT_NAME}wefADf24sf.$(_time).tmp"
    return 0
  elif [ "$LE_TEMP_DIR" ] && mkdir -p "$LE_TEMP_DIR"; then
    echo "/$LE_TEMP_DIR/wefADf24sf.$(_time).tmp"
    return 0
  fi
  _err "Can not create temp file."
}

_egrep_o() {
  if ! egrep -o "$1" 2>/dev/null; then
    sed -n 's/.*\('"$1"'\).*/\1/p'
  fi
}

_ss() {
  _port="$1"

  if _exists "ss" ; then
    _debug "Using: ss"
    ss -ntpl | grep ":$_port "
    return 0
  fi

  if _exists "netstat" ; then
    _debug "Using: netstat"
    if netstat -h 2>&1 | grep "\-p proto" >/dev/null ; then
      #for windows version netstat tool
      netstat -anb -p tcp | grep "LISTENING" | grep ":$_port "
    else
      if netstat -help 2>&1 | grep "\-p protocol" >/dev/null ; then
        netstat -an -p tcp | grep LISTEN | grep ":$_port "
      elif netstat -help 2>&1 | grep -- '-P protocol' >/dev/null ; then
        #for solaris
        netstat -an -P tcp | grep "\.$_port " | grep "LISTEN"
      else
        netstat -ntpl | grep ":$_port "
      fi
    fi
    return 0
  fi

  return 1
}

#Usage: multiline
_base64() {
  if [ "$1" ] ; then
    openssl base64 -e
  else
    openssl base64 -e | tr -d '\r\n'
  fi
}

#Usage: hashalg  [outputhex]
#Output Base64-encoded digest
_digest() {
  alg="$1"
  if [ -z "$alg" ] ; then
    _usage "Usage: _digest hashalg"
    return 1
  fi

  outputhex="$2"

  if [ "$alg" = "sha256" ] ; then
    if [ "$outputhex" ] ; then
      echo $(openssl dgst -sha256 -hex | cut -d = -f 2)
    else
      openssl dgst -sha256 -binary | _base64
    fi
  else
    _err "$alg is not supported yet"
    return 1
  fi

}

_hasfield() {
  _str="$1"
  _field="$2"
  _sep="$3"
  if [ -z "$_field" ]; then
    _usage "Usage: str field  [sep]"
    return 1
  fi

  if [ -z "$_sep" ]; then
    _sep=","
  fi

  for f in $(echo "$_str" | tr "$_sep" ' '); do
    if [ "$f" = "$_field" ]; then
      _debug "'$_str' contains '$_field'"
      return 0 #contains ok
    fi
  done
  _debug "'$_str' does not contain '$_field'"
  return 1 #not contains
}


CF_Linux="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64"
CF_MAC="https://github.com/cloudflare/cloudflared/releases/download/2022.10.3/cloudflared-darwin-amd64.tgz"
CF_Win="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe"


if [ -z "$TestingDomain" ]; then
    if [ -z "$CF_BIN" ] || [ ! -x "$CF_BIN" ]; then
      if _exists "cloudflared" ; then
        _info "Command cloudflared is found, so, use it."
        CF_BIN="cloudflared"
      else
        _os_name="$(uname)"
        _info _os_name "$_os_name"
        case "$_os_name" in
          CYGWIN_NT* | MINGW*)
            _debug "cygwin"
            export CF_BIN="$(pwd)/cloudflared.exe"
            CF_LINK="$CF_Win"
            ;;
          Linux)
            _debug "Linux"
            export CF_BIN="$(pwd)/cloudflared"
            CF_LINK="$CF_Linux"
            ;;
          Darwin)
            _debug "Darwin"
            export CF_BIN="$(pwd)/cloudflared"
            CF_LINK="$CF_MAC"
            ;;            
          *)
            _err "Not supported: $_os_name"
            exit 1
            ;;
        esac

        if [ ! -f "$CF_BIN" ]; then
          _info "Download from $CF_LINK"
          if [ "$CF_LINK" = "$CF_Linux" ]; then
            if ! curl -L "$CF_LINK" >"$CF_BIN"; then
              _err "Download error."
              exit 1
            fi
            chmod +x "$CF_BIN"
          elif [ "$CF_LINK" = "$CF_MAC" ]; then
            if ! curl -L "$CF_LINK" >cf.tgz; then
              _err "Download error."
              exit 1
            fi

            if ! tar -xzf cf.tgz; then
              _err "unzip error."
              exit 1
            fi

          else
            if ! curl -L "$CF_LINK" > cloudflared.exe; then
              _err "can not download: $latest_url"
              exit 1
            fi
            chmod +x "$CF_BIN"
          fi
        fi

        if [ ! -f "$CF_BIN" ]; then
          _err "Please install cloudflared command, or specify CF_BIN=$CF_BIN pointing to the cloudflared binary. see: $NGROK_WIKI"
          exit 1
        fi
      fi
    fi

    ng_temp_1="cf.tmp"
    _info "ng_temp_1" "$ng_temp_1"
    $CF_BIN update
    if [ "$Le_HTTPPort" ]; then
      $CF_BIN tunnel --url http://localhost:$Le_HTTPPort >$ng_temp_1 2>&1 &
    else
      $CF_BIN tunnel --url http://localhost >$ng_temp_1 2>&1 &
    fi
    CF_PID="$!"
    _debug "cf pid: $CF_PID"

    MaxWait=60;#seconds
    _wait=0;
    while [ $_wait -le $MaxWait ]; do
      sleep 10
      _wait=$((_wait + 10))
      ng_domain_1="$(cat "$ng_temp_1" | grep https:// | grep trycloudflare.com | grep -v api.trycloudflare.com | head -1 | cut -d '|' -f 2 | tr -d ' ' | cut -d '/' -f 3)"
      _info "ng_domain_1" "$ng_domain_1"

      if [ -z "$ng_domain_1" ] ; then
        cat "$ng_temp_1"
        _err "Can not get cf domain."
        continue
      fi
      TestingDomain="$ng_domain_1"
      while ! grep "Generated Connector ID" "$ng_temp_1"; do
        _info "wait for connection to establish..."
        cat "$ng_temp_1"
        sleep 3
      done
      sleep 3
      cat "$ng_temp_1"
      break
    done;
    if [ -z "$TestingDomain" ] ; then
      cat "$ng_temp_1"
      _err "Can not get cf domain."
      exit 1
    fi
fi

if [ -z "$TestingDomain" ] && [ -z "$TEST_DNS" ]; then
  _err "The TestingDomain or TestingAltDomains is not specified, see: $PROJECT"
  exit 1
fi

if [ "$TEST_IDN" ] ; then
  if [ -z "$TestingIDNDomain" ] ; then
    TestingIDNDomain="$(printf '\344\270\255')$TestingDomain"
  fi
fi


if [ "$DOCKER_OS" = "centos:5" ] \
 || [ "$DOCKER_OS" = "gentoo/stage3" ] ; then
 NO_ECC_CASES="1"
 if ! grep "insecure" ~/.curlrc >/dev/null 2>&1; then
   echo insecure >>~/.curlrc
 fi
 NO_HMAC_CASES="1"
 TEST_DNS=""
fi 


#file subname issuername
_assertcert() {
  filename="$1"
  subname="$2"
  issuername="$3"
  printf "$filename is cert ? "
  subj="$(echo  $(openssl x509  -in $filename  -text  -noout | grep 'Subject:.*CN *=' | _egrep_o  " CN *=.*" | cut -d '=' -f 2 | cut -d / -f 1))"
  if [ -z "$subj" ]; then
    #empty subject, let's try dns alt names.
    subj="$(echo \"$(openssl x509  -in $filename  -text  -noout | grep ' *DNS:' | tr -d ' '),\" | _egrep_o "DNS:$subname," | sed 's/DNS://g' | tr -d ,)"
  fi
  printf "'$subj'"
  if _contains "$subj" "$subname" || _isIP "$subname"; then
    if [ "$issuername" ] ; then
      issuer="$(echo $(openssl x509 -in $filename -text -noout | grep 'Issuer:' | _egrep_o "CN *=[^,]*" | cut -d = -f 2))"
      printf " '$issuer'"
      if ! _contains "$issuer" "$issuername"; then
        __fail "Expected issuer is: '$issuername', but was: '$issuer'"
        return 1
      fi
    fi
    __ok ""
    return 0
  else
    __fail "Expected subject is: '$subname', but was: '$subj'"
    return 1
  fi
}

#cmd
#The command output goes to cmd.log while it runs. Without a timeout, a
#command that blocks forever (e.g. a curl call the server never answers)
#would hang until the CI job is killed and cmd.log would be lost with the
#container, leaving no clue at all (issue #4145). So kill the command after
#LE_CMD_TIMEOUT seconds (default 1 hour) and dump cmd.log.
_assertcmd() {
  __cmd="$1"
  printf "%s" "$__cmd"

  eval "$__cmd > \"cmd.log\" 2>&1 &"
  __cmd_pid=$!
  __cmd_waited=0
  __cmd_timeout="${LE_CMD_TIMEOUT:-3600}"
  while kill -0 "$__cmd_pid" 2>/dev/null; do
    if [ "$__cmd_waited" -ge "$__cmd_timeout" ]; then
      kill "$__cmd_pid" 2>/dev/null
      sleep 3
      kill -9 "$__cmd_pid" 2>/dev/null
      wait "$__cmd_pid" 2>/dev/null
      __fail "timed out after $__cmd_timeout seconds"
      cat "cmd.log" >&2
      return 1
    fi
    sleep 5
    __cmd_waited=$((__cmd_waited + 5))
  done
  wait "$__cmd_pid"
  if [ "$?" = "0" ] ; then
    __ok ""
  else
    __fail ""
    if [ "$DEBUG" ] ; then
      cat "cmd.log" >&2
    fi
    return 1
  fi
  return 0
}

#file
_assertexists() {
  __file="$1"
  if [ -e "$__file" ] ; then
    printf "$__file exists."
    __ok ""
  else
    printf "$__file missing."
    __fail ""
    return 1
  fi
  return 0
}

#file
_assertnotexists() {
  __file="$1"
  if [ ! -e "$__file" ] ; then
    printf "$__file no exists."
    __ok ""
  else
    printf "$__file is there."
    __fail ""
    return 1
  fi
  return 0
}

_assertequals() {
  if [ "$1" = "$2" ] ; then
    printf "equals $1"
    __ok ""
  else
    __fail "Failed"
    _err "Expected:$1"
    _err "But was:$2"
  fi
}

#file1 file2
_assertfileequals(){
  file1="$1"
  file2="$2"
  if [ "$(cat "$file1" | _digest  sha256)" = "$(cat "$file2" | _digest  sha256)" ] ; then
    printf -- "'$file1' equals '$2'"
    __ok
  else
    __fail "Failed"
  fi
}

_run() {
  _test="$1"
  _info "==Running $_test please wait"
  lehome="$DEFAULT_HOME"
  export STAGE
  export DEBUG

  if [ "$_test" != "le_test_installtodir" ] && [ "$_test" != "le_test_install_config_home" ]; then
    cd acme.sh;
    ./$PROJECT_ENTRY install > /dev/null
    cd ..
  fi

  #the temp homes of _kl_tmphome go under this dir, removed after the case
  TMPHOME_ROOT="$(mktemp -d 2>/dev/null)"
  _r="0"
  if ! ( $_test ) ; then
    _r="1"
  fi
  if [ "$_r" = "0" ]; then
    _debug "Run Success"
  else
    _err "Run Failed"
  fi
  if [ ! "$DEBUG" ] ; then
    _clean_domain "$TestingDomain"
    if [ -f "$lehome/$PROJECT_ENTRY" ] ; then
      $lehome/$PROJECT_ENTRY --uninstall >/dev/null
    fi
    if [ "$TMPHOME_ROOT" ] && [ -d "$TMPHOME_ROOT" ] ; then
      rm -rf "$TMPHOME_ROOT"
    fi
  fi
  rm -f "$lehome/account.conf"
  _debug "_r" "$_r"
  _info "------------------------------------------"
  return $_r
}

####################################################
_setup() {
  if [ "$TEST_LOCAL" = "1" ] ; then
    _info "TEST_LOCAL skip setup."
    return 0
  fi
  if [ -d acme.sh ] ; then
    rm -rf acme.sh 
  fi
  if [ ! "$BRANCH" ] ; then
    BRANCH="dev"
  fi
  _info "Testing branch: $BRANCH"
  if command -v tar > /dev/null ; then
    link="$lezip/$BRANCH.tar.gz"
    curl -OL "$link" >/dev/null 2>&1
    tar xzf "$BRANCH.tar.gz"  >/dev/null 2>&1
    mv "acme.sh-$BRANCH" acme.sh
  elif command -v git > /dev/null ; then
    rm -rf acme.sh
    git clone $legit -b $BRANCH
  else
    _err "Can not get acme.sh source code. tar or git must be installed"
    return 1
  fi
  lehome="$DEFAULT_HOME"
  if [ -f "$lehome/$PROJECT_ENTRY" ] ; then
    $lehome/$PROJECT_ENTRY --uninstall >/dev/null 2>&1
  fi

  if [ -d "$DEFAULT_HOME" ] ; then
    rm -rf "$DEFAULT_HOME"
  fi

  #reuse ca account keys for the low acount rate limit
  if [ -d "ca" ]; then
    mkdir -p "$DEFAULT_HOME"
    cp -r ca "$DEFAULT_HOME/"
    #the glob only expands outside the quotes, and acme.sh moved ca.conf one
    #level deeper (ca/<host>/<dir>) when it started keying on the server path
    rm -f "$DEFAULT_HOME"/ca/*/ca.conf "$DEFAULT_HOME"/ca/*/*/ca.conf
  fi

}


le_test_dependencies() {
  dependencies="curl crontab openssl"
  for cmd in $dependencies 
  do
    if command -v $cmd > /dev/null ; then
      printf "$cmd installed." 
      __ok
    else
      printf "$cmd not installed"
      __fail
      return 1
    fi
  done
  if command -v socat > /dev/null ; then
      printf "socat installed." 
      __ok
  else
    if command -v python > /dev/null ; then
      printf "python installed." 
      __ok
      return
    fi
    if command -v python3 > /dev/null ; then
      printf "python3 installed." 
      __ok
      return
    fi
    if command -v python2 > /dev/null ; then
      printf "python2 installed." 
      __ok
      return
    fi
    printf "python not installed"
    __fail
    return 1
  fi
}

le_test_install() {
  lehome="$DEFAULT_HOME"

  cd acme.sh;
  _assertcmd  "./$PROJECT_ENTRY --install" || return
  cd ..

  _assertexists "$lehome/$PROJECT_ENTRY" || return
  _c_entry="$(crontab -l | grep $PROJECT_ENTRY)"
  _assertcmd "_contains '$_c_entry' '\\* \\* \\* \"$lehome\"/$PROJECT_ENTRY --cron --home \"$lehome\" > /dev/null'" || return

  _assertcmd "$lehome/$PROJECT_ENTRY --uninstall" ||  return
  _assertnotexists "$lehome/$PROJECT_ENTRY" ||  return
  _assertequals "" "$(crontab -l | grep $PROJECT_ENTRY)"||  return
}


le_test_install_packaged() {
  lehome="$DEFAULT_HOME"

  if ! grep "ACME_PACKAGED" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, no ACME_PACKAGED support in this branch"
    return 0
  fi

  #remove the copy pre-installed by _run
  if [ -f "$lehome/$PROJECT_ENTRY" ]; then
    $lehome/$PROJECT_ENTRY --uninstall > /dev/null
  fi

  ACME_PACKAGED=1
  export ACME_PACKAGED

  cd acme.sh;
  _assertcmd  "./$PROJECT_ENTRY --install" || return
  cd ..

  #the script must not be copied into $lehome
  _assertnotexists "$lehome/$PROJECT_ENTRY" || return
  _assertexists "$lehome/account.conf" || return
  #the cron job and the alias point to the current script instead of a copy;
  #the script path may be quoted: "/path/acme.sh" --cron
  _c_entry="$(crontab -l | grep "$PROJECT_ENTRY\"* --cron")"
  _assertcmd "_contains '$_c_entry' '/acme.sh/$PROJECT_ENTRY\"* --cron --home \"$lehome\"'" || return
  _assertcmd "grep 'alias $PROJECT_ENTRY' '$lehome/$PROJECT_ENTRY.env' | grep '/acme.sh/$PROJECT_ENTRY' > /dev/null" || return

  #--upgrade must refuse and point to the package manager
  if sh "acme.sh/$PROJECT_ENTRY" --upgrade > packaged.log 2>&1 ; then
    __fail "--upgrade should fail when ACME_PACKAGED is set"
    return 1
  fi
  __pk_refused=""
  case "$(cat packaged.log)" in
    *ACME_PACKAGED*) __pk_refused="1" ;;
  esac
  if [ "$__pk_refused" = "1" ]; then
    printf "%s" "--upgrade refused."
    __ok ""
  else
    __fail "no refusal message: $(cat packaged.log)"
    return 1
  fi

  _assertcmd "sh 'acme.sh/$PROJECT_ENTRY' --uninstall > /dev/null" || return
  _assertequals "" "$(crontab -l | grep $PROJECT_ENTRY)" || return
  ACME_PACKAGED=""
}

#--install-cronjob must not add a second entry, and --uninstall-cronjob must
#remove it, whether the acme.sh path in the existing entry is quoted or not
le_test_cronjob_quoted_path() {
  lehome="$DEFAULT_HOME"

  if ! grep "ACME_PACKAGED" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, no ACME_PACKAGED support in this branch"
    return 0
  fi
  #only branches that quote the script path write "/path/acme.sh" --cron
  if ! grep 'lesh="\\"\$_script\\""' "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, this branch does not quote the script path in the cron job"
    return 0
  fi

  #remove the copy pre-installed by _run, so the cron job calls the current script
  if [ -f "$lehome/$PROJECT_ENTRY" ]; then
    $lehome/$PROJECT_ENTRY --uninstall > /dev/null
  fi

  ACME_PACKAGED=1
  export ACME_PACKAGED

  cd acme.sh;
  _assertcmd  "./$PROJECT_ENTRY --install" || return
  cd ..

  #crontab on SunOS reads stdin with "--"; "-" would be taken as a file name
  if uname -a | grep SunOS >/dev/null; then
    _crontab_stdin="crontab --"
  else
    _crontab_stdin="crontab -"
  fi

  _script="$(pwd)/acme.sh/$PROJECT_ENTRY"
  for _form in "$_script" "\"$_script\""; do
    printf "%s\n" "0 0 * * * $_form --cron --home \"$lehome\" > /dev/null" "1 1 * * * true keep-this-job" | $_crontab_stdin
    #the seeded table must be in place, or the checks below prove nothing
    _assertequals "1" "$(crontab -l | grep -c "$PROJECT_ENTRY\"* --cron")" || return
    _assertequals "1" "$(crontab -l | grep -c "keep-this-job")" || return
    _assertcmd "sh 'acme.sh/$PROJECT_ENTRY' --install-cronjob > /dev/null" || return
    _assertequals "1" "$(crontab -l | grep -c "$PROJECT_ENTRY\"* --cron")" || return
    _assertcmd "sh 'acme.sh/$PROJECT_ENTRY' --uninstall-cronjob > /dev/null" || return
    _assertequals "" "$(crontab -l | grep "$PROJECT_ENTRY")" || return
    _assertequals "1" "$(crontab -l | grep -c "keep-this-job")" || return
  done

  _assertcmd "sh 'acme.sh/$PROJECT_ENTRY' --uninstall > /dev/null" || return
  ACME_PACKAGED=""
}

#--uninstall must remove the shell alias when the script directory holds a
#space: the cron entry then quotes the script path, which used to shift the
#fields uninstallcronjob() read --home from
le_test_uninstall_script_dir_with_space() {
  lehome="$DEFAULT_HOME"

  if ! grep "ACME_PACKAGED" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, no ACME_PACKAGED support in this branch"
    return 0
  fi
  #only branches that quote the script path write "/path/acme.sh" --cron
  if ! grep 'lesh="\\"\$_script\\""' "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, this branch does not quote the script path in the cron job"
    return 0
  fi

  #remove the copy pre-installed by _run, so the cron job calls the current script
  if [ -f "$lehome/$PROJECT_ENTRY" ]; then
    $lehome/$PROJECT_ENTRY --uninstall > /dev/null
  fi

  _space_dir="$(pwd)/script dir"
  rm -rf "$_space_dir"
  mkdir -p "$_space_dir"
  cp -R acme.sh "$_space_dir/"
  PROFILE="$(pwd)/alias-test.profile"
  : > "$PROFILE"
  export PROFILE
  ACME_PACKAGED=1
  export ACME_PACKAGED

  _assertcmd "cd '$_space_dir/acme.sh' && ./$PROJECT_ENTRY --install > /dev/null" || return
  _assertequals "1" "$(crontab -l | grep -c "script dir/acme.sh/$PROJECT_ENTRY\" --cron")" || return
  _assertequals "1" "$(grep -c "$lehome/$PROJECT_ENTRY.env" "$PROFILE")" || return
  _assertcmd "sh '$_space_dir/acme.sh/$PROJECT_ENTRY' --uninstall > /dev/null" || return
  _assertequals "0" "$(grep -c "$lehome/$PROJECT_ENTRY.env" "$PROFILE")" || return
  _assertequals "" "$(crontab -l | grep "$PROJECT_ENTRY")" || return

  rm -rf "$_space_dir" "$PROFILE"
  PROFILE=""
  ACME_PACKAGED=""
}

le_test_install_completion() {
  lehome="$DEFAULT_HOME"

  if [ ! -f "acme.sh/$PROJECT_ENTRY.completion" ]; then
    _info "Skipped, no $PROJECT_ENTRY.completion in this branch"
    return 0
  fi

  cd acme.sh;
  _assertcmd  "./$PROJECT_ENTRY --install" || return
  cd ..

  _assertexists "$lehome/$PROJECT_ENTRY.completion" || return
  _assertcmd "grep '$PROJECT_ENTRY.completion' '$lehome/$PROJECT_ENTRY.env' > /dev/null" || return
  #the completion file must be a no-op when sourced by a non-bash shell
  _assertcmd "sh -c '. \"$lehome/$PROJECT_ENTRY.completion\"' > /dev/null 2>&1" || return
  if _exists bash; then
    _assertcmd "bash -n \"$lehome/$PROJECT_ENTRY.completion\"" || return
    __completion_out="$(bash -c ". '$lehome/$PROJECT_ENTRY.completion'; COMP_WORDS=($PROJECT_ENTRY --insta); COMP_CWORD=1; _acme_sh_completion; echo \"\${COMPREPLY[*]}\"")"
    case "$__completion_out" in
    *--install-cronjob*)
      printf "completion candidates: '%s'" "$__completion_out"
      __ok
      ;;
    *)
      __fail "completion candidates wrong: '$__completion_out'"
      return 1
      ;;
    esac
  fi
  _assertcmd "$lehome/$PROJECT_ENTRY --uninstall  > /dev/null" ||  return
  _assertnotexists "$lehome/$PROJECT_ENTRY.completion" ||  return
}


le_test_installtodir() {
  lehome="$HOME/myle"
  if [ -d "$lehome" ] ; then
    rm -rf "$lehome"
  fi
  cd acme.sh;
  LE_WORKING_DIR=$lehome
  export LE_WORKING_DIR
  _assertcmd "./$PROJECT_ENTRY --install" ||  return
  LE_WORKING_DIR=""
  cd ..

  _assertexists "$lehome/$PROJECT_ENTRY" ||  return
  _c_entry="$(crontab -l | grep $PROJECT_ENTRY)"
  _assertcmd "_contains '$_c_entry' '\\* \\* \\* \"$lehome\"/$PROJECT_ENTRY --cron --home \"$lehome\" > /dev/null'" || return

  _assertcmd "$lehome/$PROJECT_ENTRY --uninstall" ||  return
  _assertnotexists "$lehome/$PROJECT_ENTRY" ||  return
  _assertequals "" "$(crontab -l | grep $PROJECT_ENTRY)" ||  return
  if [ -z "$DEBUG" ]; then
    rm -rf "$lehome"
  fi
}


le_test_install_config_home() {
  lehome="$DEFAULT_HOME"
  confighome="$HOME/etc/acme"

  cd acme.sh;
  _assertcmd  "./$PROJECT_ENTRY --install --config-home $confighome" || return
  cd ..

  _assertexists "$lehome/$PROJECT_ENTRY" || return
  _c_entry="$(crontab -l | grep $PROJECT_ENTRY)"
  _assertcmd "_contains '$_c_entry' '\\* \\* \\* \"$lehome\"/$PROJECT_ENTRY --cron --home \"$lehome\" --config-home \"$confighome\" > /dev/null'" || return
  _assertexists "$confighome/account.conf" || return
  _assertnotexists "$lehome/account.conf" || return
  _assertcmd "$lehome/$PROJECT_ENTRY --cron --config-home $confighome > /dev/null" ||  return
  _assertcmd "$lehome/$PROJECT_ENTRY --uninstall --config-home $confighome > /dev/null" ||  return
  _assertexists "$confighome/account.conf" || return
  _assertnotexists "$lehome/account.conf" || return
  if [ -z "$DEBUG" ]; then
    rm -rf "$confighome"
  fi
}


#--install-online and --upgrade where /usr/bin/env is missing, as on a router
#with a read-only /usr: line 1 of acme.sh could not run, "./acme.sh: not found".
#env is moved away for the run, so only in a container.
#https://github.com/acmesh-official/acme.sh/issues/7546
le_test_install_online_no_env() {
  lehome="$DEFAULT_HOME"

  if ! grep "! -x /usr/bin/env" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, this branch needs /usr/bin/env"
    return 0
  fi
  #curl only: wget cannot read file://
  if [ ! -f /.dockerenv ] || ! command -v curl >/dev/null || [ "${ACME_USE_WGET:-0}" != "0" ]; then
    _info "Skipped, needs a docker container with curl"
    return 0
  fi

  #remove the copy pre-installed by _run
  if [ -f "$lehome/$PROJECT_ENTRY" ]; then
    $lehome/$PROJECT_ENTRY --uninstall > /dev/null
  fi

  #the archive of the branch "noenv" comes from a local folder, not from GitHub
  _ne_dir="${TMPHOME_ROOT:-$(pwd)}/no_env"
  mkdir -p "$_ne_dir/archive" "$_ne_dir/acme.sh-noenv" "$_ne_dir/run"
  sed "s|^PROJECT=.*|PROJECT=\"file://$_ne_dir\"|" "acme.sh/$PROJECT_ENTRY" > "$_ne_dir/acme.sh-noenv/$PROJECT_ENTRY"
  (cd "$_ne_dir" && tar czf archive/noenv.tar.gz acme.sh-noenv)
  BRANCH=noenv
  #no bash shebang, line 1 stays as --install-online leaves it
  NO_DETECT_SH=1
  export BRANCH NO_DETECT_SH

  #with env, line 1 is not touched
  _assertcmd "(cd '$_ne_dir/run' && sh '$_ne_dir/acme.sh-noenv/$PROJECT_ENTRY' --install-online > /dev/null)" || return
  _assertequals "#!/usr/bin/env sh" "$(sed -n 1p "$lehome/$PROJECT_ENTRY")" || return
  _assertcmd "$lehome/$PROJECT_ENTRY --uninstall > /dev/null" || return

  if ! mv /usr/bin/env /usr/bin/env.off; then
    __fail "cannot move /usr/bin/env away"
    return 1
  fi
  _ne_install="$(cd "$_ne_dir/run" && sh "$_ne_dir/acme.sh-noenv/$PROJECT_ENTRY" --install-online 2>&1)"
  _ne_install_rc="$?"
  _ne_line1="$(sed -n 1p "$lehome/$PROJECT_ENTRY")"
  #the installed copy is called directly, like the cron job does
  _ne_upgrade="$("$lehome/$PROJECT_ENTRY" --upgrade --force 2>&1)"
  _ne_upgrade_rc="$?"
  "$lehome/$PROJECT_ENTRY" --version > /dev/null 2>&1
  _ne_version_rc="$?"
  mv /usr/bin/env.off /usr/bin/env

  if [ "$_ne_install_rc" != "0" ]; then
    __fail "--install-online: exit code $_ne_install_rc, $_ne_install"
    return 1
  fi
  _assertequals "#!/bin/sh" "$_ne_line1" || return
  if [ "$_ne_upgrade_rc" != "0" ]; then
    __fail "--upgrade: exit code $_ne_upgrade_rc, $_ne_upgrade"
    return 1
  fi
  _assertequals "0" "$_ne_version_rc" || return
  _assertcmd "$lehome/$PROJECT_ENTRY --uninstall > /dev/null" || return
}

#the same for "sh ./acme.sh --install" in a git clone: it installed, but the
#cron job runs the installed copy directly, and that could not start.
le_test_install_no_env() {
  if ! grep '_setShebang "$LE_WORKING_DIR/$PROJECT_ENTRY" "#!/bin/sh"' "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, the installed copy needs /usr/bin/env in this branch"
    return 0
  fi
  if [ ! -f /.dockerenv ]; then
    _info "Skipped, needs a docker container"
    return 0
  fi

  _nc_home="${TMPHOME_ROOT:-$(pwd)}/install_no_env"
  #no bash shebang, line 1 stays as the copy step leaves it
  NO_DETECT_SH=1
  export NO_DETECT_SH

  #with env, line 1 is not touched
  _assertcmd "(cd acme.sh && sh ./$PROJECT_ENTRY --install --nocron --noprofile --home '$_nc_home' > /dev/null)" || return
  _assertequals "#!/usr/bin/env sh" "$(sed -n 1p "$_nc_home/$PROJECT_ENTRY")" || return

  if ! mv /usr/bin/env /usr/bin/env.off; then
    __fail "cannot move /usr/bin/env away"
    return 1
  fi
  _nc_install="$(cd acme.sh && sh "./$PROJECT_ENTRY" --install --nocron --noprofile --home "$_nc_home" 2>&1)"
  _nc_install_rc="$?"
  _nc_line1="$(sed -n 1p "$_nc_home/$PROJECT_ENTRY")"
  "$_nc_home/$PROJECT_ENTRY" --version > /dev/null 2>&1
  _nc_version_rc="$?"
  #a folder in the way: line 1 cannot be changed, so the install must fail
  mkdir -p "$_nc_home/$PROJECT_ENTRY.tmp/$PROJECT_ENTRY"
  (cd acme.sh && sh "./$PROJECT_ENTRY" --install --nocron --noprofile --home "$_nc_home" > /dev/null 2>&1)
  _nc_blocked_rc="$?"
  mv /usr/bin/env.off /usr/bin/env

  if [ "$_nc_install_rc" != "0" ]; then
    __fail "--install: exit code $_nc_install_rc, $_nc_install"
    return 1
  fi
  _assertequals "#!/bin/sh" "$_nc_line1" || return
  _assertequals "0" "$_nc_version_rc" || return
  _assertequals "1" "$_nc_blocked_rc" || return
}

#_setShebang must keep the file when the copy cannot be written (disk full):
#only the shebang was left, a script that does nothing and exits with 0
le_test_set_shebang() {
  _ss_file="${TMPHOME_ROOT:-$(pwd)}/set_shebang.sh"
  printf "%s\n" "#!/usr/bin/env sh" "exit 3" > "$_ss_file"
  _ss_want="$(printf "%s\n" "#!/bin/sh" "exit 3")"
  _assertcmd "sh acme.sh/$PROJECT_ENTRY _setShebang '$_ss_file' '#!/bin/sh'" || return
  _assertequals "$_ss_want" "$(cat "$_ss_file")" || return

  #this text came with the fix, and it is not the line under test
  if ! grep "! -x /usr/bin/env" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped the failed copy, not checked in this branch"
    return 0
  fi
  #a folder in the way with a folder of the same name inside: cp must fail
  mkdir -p "$_ss_file.tmp/set_shebang.sh"
  if sh "acme.sh/$PROJECT_ENTRY" _setShebang "$_ss_file" "#!/bin/bash" >/dev/null 2>&1; then
    __fail "_setShebang should fail when the copy fails"
    return 1
  fi
  _assertequals "$_ss_want" "$(cat "$_ss_file")" || return
}


#Fails the case when TestingDomain is not set.
_need_domain() {
  if [ -z "$TestingDomain" ] ; then
    __fail "Please define TestingDomain and try again."
    return 1
  fi
}

#var
#True, after a note, when the variable is set: the caller skips the case.
_skip_if() {
  eval "_si_v=\"\$$1\""
  if [ "$_si_v" ] ; then
    _info "Skipped by $1"
    return 0
  fi
  return 1
}

#var
#True, after a note, when the variable is empty: the caller skips the case.
_skip_unless() {
  eval "_su_v=\"\$$1\""
  if [ -z "$_su_v" ] ; then
    _info "Skipped by $1"
    return 0
  fi
  return 1
}

#domain
#Removes the cert dirs of the domain, RSA and ECC.
_clean_domain() {
  rm -rf "$lehome/$1"
  rm -rf "$lehome/$1$ECC_SUFFIX"
}

#domain [--ecc] [clean]
#Revokes the cert of the domain unless NO_REVOKE is set. With "clean" the
#domain key and csr are removed too, so the next order makes new ones.
_revoke_domain() {
  if [ "$NO_REVOKE" ]; then
    return 0
  fi
  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --revoke -d $1 $2" ||  return
  if [ "$3" = "clean" ]; then
    _rd_dir="$lehome/$1"
    if [ "$2" = "--ecc" ] || [ ! -d "$_rd_dir" ]; then
      _rd_dir="$lehome/$1$ECC_SUFFIX"
    fi
    rm -f "$_rd_dir/$1.key" "$_rd_dir/$1.csr"
  fi
}

#Makes an empty ./certs and sets cert, key, ca and full to the files the
#install options write there.
_mk_certdir() {
  certdir="$(pwd)/certs"
  rm -rf "$certdir"
  mkdir -p "$certdir"
  cert="$certdir/domain.cer"
  key="$certdir/domain.key"
  ca="$certdir/ca.cer"
  full="$certdir/full.cer"
}

#The install options under their old names, to the files of _mk_certdir.
_install_args_old() {
  printf '%s\n' "--certpath '$cert' --keypath '$key' --capath '$ca' --reloadcmd 'echo this is reload' --fullchainpath '$full'"
}

#The install options under their new names, to the files of _mk_certdir.
_install_args_new() {
  printf '%s\n' "--cert-file '$cert' --key-file '$key' --ca-file '$ca' --reloadcmd 'echo this is reload' --fullchain-file '$full'"
}

#certdir domain
#The installed files of _mk_certdir equal the ones in the cert dir.
_assert_installed() {
  _assertfileequals "$1/$2.cer" "$cert" ||  return
  _assertfileequals "$1/$2.key" "$key" ||  return
  _assertfileequals "$1/ca.cer" "$ca" ||  return
  _assertfileequals "$1/fullchain.cer" "$full" ||  return
}

#issue-args [after-issue-check] [renew-in-quick-test]
#Standalone issue of TestingDomain with the given args, revoke, a forced
#renewal from the saved domain conf, revoke. after-issue-check is a function
#run after the issue. The renewal is skipped by QUICK_TEST, unless the third
#arg is "always". Call _mk_certdir first when the args use its files.
_standalone_issue_renew() {
  _need_domain || return
  _clean_domain "$TestingDomain"
  _assertcmd "$lehome/$PROJECT_ENTRY  --server \"$TEST_ACME_Server\"  --issue -d $TestingDomain --standalone $1" ||  return
  if [ "$2" ]; then
    $2 || return
  fi
  _revoke_domain "$TestingDomain" "" clean || return
  _mk_certdir

  if [ "$3" != "always" ] && _skip_if QUICK_TEST; then
    return 0
  fi

  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --renew --server \"$TEST_ACME_Server\" -d $TestingDomain --force" ||  return
  _revoke_domain "$TestingDomain" || return
  rm -rf "$certdir"
}

le_test_standandalone_renew_v2() {
  _mk_certdir
  _standalone_issue_renew "$(_install_args_old)" "" always
}


#--install-cert after the issue, to the new-style install options. Let's
#Encrypt separates the certs of a chain with a blank line, ZeroSSL doesn't,
#none of the installed files may have one.
_sbl_install_check() {
  _assertcmd "$lehome/$PROJECT_ENTRY --install-cert -d \"$TestingDomain\" $(_install_args_new)" ||  return
  #the default keylength is ECC, so the issuer is the ECC CA
  _assertcert "$cert" "$TestingDomain" "$CA_ECDSA" || return

  #spell out space and tab: Solaris grep has no [[:space:]] class
  _sbl_tab="$(printf '\t')"
  for _sbl_file in "$cert" "$ca" "$full" ; do
    printf "%s has no blank line ? " "$_sbl_file"
    _sbl_count="$(grep -c "^[ $_sbl_tab]*\$" "$_sbl_file")"
    _assertText "0" "$_sbl_count"  ||  return
    __ok ""
  done
}

le_test_standandalone_renew_localaddress_v2() {
  _mk_certdir
  _standalone_issue_renew "--local-address 0.0.0.0" _sbl_install_check
}


le_test_standandalone_listen_v4_v2() {
  _mk_certdir
  _standalone_issue_renew "--listen-v4 $(_install_args_new)"
}


le_test_standandalone_listen_v6_v2() {
  _skip_unless TEST_IPV6 && return 0
  _mk_certdir
  _standalone_issue_renew "--listen-v6 $(_install_args_old)"
}

#both options must survive in the domain conf, they used to be mutually
#exclusive, so the renewal silently fell back to a single family.
#The default key type is ECC, so the cert dir carries the _ecc suffix.
_lb_conf_check() {
  _lb_conf="$(cat $lehome/${TestingDomain}*/$TestingDomain.conf 2>/dev/null)"
  _lb_conf_v4=missing
  case "$_lb_conf" in
  *Le_Listen_V4=*) _lb_conf_v4=ok ;;
  esac
  _assertText "ok" "$_lb_conf_v4"  ||  return
  _lb_conf_v6=missing
  case "$_lb_conf" in
  *Le_Listen_V6=*) _lb_conf_v6=ok ;;
  esac
  _assertText "ok" "$_lb_conf_v6"  ||  return
}

le_test_standandalone_listen_v4_v6_v2() {
  _mk_certdir
  _standalone_issue_renew "--listen-v4 --listen-v6 $(_install_args_new)" _lb_conf_check
}

le_test_standandalone_deactivate_v2() {
  lehome="$DEFAULT_HOME"
  _need_domain || return

  #step-ca cannot deactivate an authorization: it routes POSTs to the authz
  #url through isPostAsGet and answers {"status":"deactivated"} with
  #"expected POST-as-GET" (smallstep/certificates acme/api/handler.go).
  case "$(echo "$TEST_ACME_Server" | tr '[A-Z]' '[a-z]')" in
  https://localhost:9000/acme/acme/directory)
    _info "Skipped: $TEST_ACME_Server does not support authorization deactivation"
    return 0
    ;;
  esac

  _clean_domain "$TestingDomain"
  _mk_certdir
  _assertcmd "$lehome/$PROJECT_ENTRY  --server \"$TEST_ACME_Server\"  --issue -d $TestingDomain --standalone $(_install_args_old)" ||  return
  _revoke_domain "$TestingDomain" "" clean || return
  _mk_certdir

  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --deactivate -d $TestingDomain" ||  return

  #Nothing is valid any more, so this new order gets a pending authorization,
  #and --deactivate must deactivate that one too. It used to POST to an empty
  #url for 6 minutes, report success and leave the authorization pending; the
  #next order then reused it and ZeroSSL answered its polls with
  #"Retry-After: 86400".
  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --deactivate -d $TestingDomain --debug 2" ||  return
  #the CA's answer to the last request, the deactivation POST; not the
  #'{"status":"deactivated"}' payload line and not an earlier response
  if grep "response='" cmd.log | sed -n '$p' | grep "\"status\": *\"deactivated\"" >/dev/null; then
    printf "%s" "pending authorization deactivated."
    __ok ""
  else
    __fail "the CA did not report the pending authorization as deactivated"
    cat cmd.log >&2
    return 1
  fi

  _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\" --issue -d $TestingDomain --standalone --force" ||  return
  rm -rf "$certdir"
}


#RFC 8555 sec 7.3.5 account key rollover: --update-account-key must switch
#the account to a new key that still maps to the SAME account on the CA.
le_test_update_account_key() {
  lehome="$DEFAULT_HOME"

  #only some CAs implement keyChange: LE staging and Pebble do; ZeroSSL and
  #ssl.com return errors and step-ca does not expose the url (PR 7080).
  _uak_server="$(echo "$TEST_ACME_Server" | tr '[A-Z]' '[a-z]')"
  _uak_supported=""
  case "$_uak_server" in
  letsencrypt_test | letsencrypt.org_test | https://acme-staging-v02.api.letsencrypt.org/directory | https://localhost:14000/dir)
    _uak_supported="1"
    ;;
  esac
  if [ -z "$_uak_supported" ]; then
    _info "Skipped: $TEST_ACME_Server does not support account key rollover"
    return 0
  fi

  #skip on acme.sh branches that do not have the feature yet
  if ! grep -- "--update-account-key" "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped: this acme.sh has no --update-account-key"
    return 0
  fi

  #make sure the account exists and capture its thumbprint
  _assertcmd "$lehome/$PROJECT_ENTRY --register-account --server \"$TEST_ACME_Server\"" || return
  _uak_print_old="$(sed -n "s/.*ACCOUNT_THUMBPRINT='\([^']*\)'.*/\1/p" cmd.log | _head_n 1)"
  _debug "_uak_print_old" "$_uak_print_old"
  if [ -z "$_uak_print_old" ]; then
    __fail "Cannot get the account thumbprint from --register-account"
    return 1
  fi

  _assertcmd "$lehome/$PROJECT_ENTRY --update-account-key --server \"$TEST_ACME_Server\"" || return
  _uak_print_new="$(sed -n "s/.*ACCOUNT_THUMBPRINT='\([^']*\)'.*/\1/p" cmd.log | _head_n 1)"
  _debug "_uak_print_new" "$_uak_print_new"
  if [ -z "$_uak_print_new" ]; then
    __fail "Cannot get the account thumbprint after the rollover"
    return 1
  fi
  if [ "$_uak_print_new" = "$_uak_print_old" ]; then
    __fail "The account thumbprint did not change after the rollover"
    return 1
  fi

  #the temporary new-key file must not survive the rollover
  if find "$lehome/ca" -name "account.key.new" 2>/dev/null | grep . >/dev/null; then
    __fail "A temporary account.key.new file was left behind"
    return 1
  fi

  #the rolled key must map to the SAME account: newAccount with it returns
  #the existing account (200), not a fresh registration (201)
  _assertcmd "$lehome/$PROJECT_ENTRY --register-account --server \"$TEST_ACME_Server\"" || return
  if ! grep "Already registered" cmd.log >/dev/null 2>&1; then
    __fail "The rolled key did not map to the existing account"
    return 1
  fi
  _uak_print_reg="$(sed -n "s/.*ACCOUNT_THUMBPRINT='\([^']*\)'.*/\1/p" cmd.log | _head_n 1)"
  _assertText "$_uak_print_new" "$_uak_print_reg" || return

  #Boulder staging may keep verifying kid-signed requests against the OLD
  #key for a few seconds after keyChange (WFE account cache / DB replica
  #lag): the next signed request gets 400 "JWS verification error" and the
  #same request succeeds seconds later. Poll a cheap kid-signed request
  #(--update-account) until the rolled key is live, so that the following
  #test cases are not hit by the stale-key window.
  _uak_maxwait=30 #seconds
  _uak_wait=0
  while [ $_uak_wait -le $_uak_maxwait ]; do
    if "$lehome/$PROJECT_ENTRY" --update-account --server "$TEST_ACME_Server" >/dev/null 2>&1; then
      break
    fi
    _info "The rolled key is not active yet, waiting 3 seconds"
    sleep 3
    _uak_wait=$((_uak_wait + 3))
  done
  if [ $_uak_wait -gt $_uak_maxwait ]; then
    __fail "The rolled account key did not become active within $_uak_maxwait seconds"
    return 1
  fi
}


#key cert curve
#Asserts the curve of an EC domain key and that the cert is for that key.
_assertkeymatchcert() {
  _akc_curve="other"
  case "$(openssl ec -in "$1" -noout -text 2>/dev/null)" in
  *"$3"*) _akc_curve="$3" ;;
  esac
  _assertText "$3" "$_akc_curve" || return
  _akc_match="differ"
  if [ "$(openssl x509 -in "$2" -noout -pubkey 2>/dev/null)" = "$(openssl ec -in "$1" -pubout 2>/dev/null)" ]; then
    _akc_match="match"
  fi
  _assertText "match" "$_akc_match" || return
}

#file1 file2
#Prints same or changed, without printing a key.
_kl_same() {
  if [ "$(cat "$1" 2>/dev/null)" = "$(cat "$2" 2>/dev/null)" ]; then
    echo "same"
  else
    echo "changed"
  fi
}


#SAN cert at the default key (ec-384), with the install options, renewed from
#the saved conf. With TEST_PREFERRED_CHAIN the order asks for that chain.
le_test_standandalone_SAN_renew_v2() {
  _skip_if NO_ECC_CASES && return 0
  lehome="$DEFAULT_HOME"
  _need_domain || return
  _clean_domain "$TestingDomain"
  _mk_certdir
  _san_dir="$lehome/$TestingDomain$ECC_SUFFIX"
  _san_chain=""
  if [ "$TEST_PREFERRED_CHAIN" ]; then
    _san_chain="--preferred-chain \"$TEST_PREFERRED_CHAIN\""
  fi

  _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue -d \"$TestingDomain\" -d \"$TestingAltDomains\" --standalone $_san_chain $(_install_args_old)" ||  return
  _assert_installed "$_san_dir" "$TestingDomain" || return
  _revoke_domain "$TestingDomain" --ecc clean || return
  _mk_certdir

  _assertcmd "$lehome/$PROJECT_ENTRY --renew --server \"$TEST_ACME_Server\" --ecc -d \"$TestingDomain\" --force" ||  return
  _assertcert "$_san_dir/$TestingDomain.cer" "$TestingDomain" "$CA_ECDSA" || return
  _assertcert "$_san_dir/ca.cer" "$CA_ECDSA" || return
  _assert_installed "$_san_dir" "$TestingDomain" || return
  _revoke_domain "$TestingDomain" --ecc || return
  rm -rf "$certdir"
}

#ec-384 at the CA: the cert and its issuer, the pkcs12 and pkcs8 exports
#(pkcs8 with its password) that the renewal makes again, the key length the
#renewal keeps, and --always-force-new-domain-key: the next key is made at
#the issue (it may be published already, TLSA) and the renewal uses it.
le_test_standandalone_ECDSA_384() {
  _skip_if QUICK_TEST && return 0
  _skip_if NO_ECC_CASES && return 0
  _skip_if NO_ECC_384 && return 0
  lehome="$DEFAULT_HOME"
  _need_domain || return

  _clean_domain "$TestingDomain"
  _e_dir="$lehome/$TestingDomain$ECC_SUFFIX"
  _e_key="$_e_dir/$TestingDomain.key"
  _e_p8=""
  if grep "Le_PKCS8Password" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1 ; then
    _e_p8="1"
  fi

  _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue --standalone -d \"$TestingDomain\" -k ec-384 --always-force-new-domain-key" ||  return
  _assertcert "$_e_dir/$TestingDomain.cer" "$TestingDomain" "$CA_ECDSA" || return
  _assertcert "$_e_dir/ca.cer" "$CA_ECDSA" || return
  _assertexists "$_e_key.next" || return

  _assertcmd "$lehome/$PROJECT_ENTRY  --server \"$TEST_ACME_Server\"  --to-pkcs12 -d $TestingDomain --password test  --ecc" ||  return
  _assertexists "$_e_dir/$TestingDomain.pfx" || return
  if [ "$_e_p8" ]; then
    _assertcmd "$lehome/$PROJECT_ENTRY  --to-pkcs8 -d $TestingDomain --password test8  --ecc" ||  return
    _assertexists "$_e_dir/$TestingDomain.pkcs8" || return
    #the exported key must be encrypted with the given password
    _assertcmd "openssl pkey -in $_e_dir/$TestingDomain.pkcs8 -passin pass:test8 -noout" || return
    #wrap the negation in a subshell: _assertcmd runs the command via eval "... &" and
    #bash drops a leading ! from a background job, so wait would see the raw status
    _assertcmd "( ! openssl pkey -in $_e_dir/$TestingDomain.pkcs8 -passin pass:wrong -noout )" || return
  fi

  #the renewal must export both files again, pkcs8 with the saved password
  rm -f "$_e_dir/$TestingDomain.pfx" "$_e_dir/$TestingDomain.pkcs8"
  _assertnotexists "$_e_dir/$TestingDomain.pfx" || return
  _assertnotexists "$_e_dir/$TestingDomain.pkcs8" || return
  #a digest, not a copy of the private key
  _e_next="$(openssl dgst -sha256 <"$_e_key.next")"
  _revoke_domain "$TestingDomain" --ecc || return
  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --renew --server \"$TEST_ACME_Server\" -d $TestingDomain --force --ecc" ||  return
  _assertText "secp384r1" "$($lehome/$PROJECT_ENTRY _readKeyLengthFromCSR "$_e_dir/$TestingDomain.csr")" || return
  _assertText "ec-384" "$(DOMAIN_CONF="$_e_dir/$TestingDomain.conf" $lehome/$PROJECT_ENTRY _readdomainconf Le_Keylength)" || return
  #the renewal used the pre-generated key and pre-generated a new one
  _assertText "$_e_next" "$(openssl dgst -sha256 <"$_e_key")" || return
  _assertkeymatchcert "$_e_key" "$_e_dir/$TestingDomain.cer" "secp384r1" || return
  _e_next_new="$(openssl dgst -sha256 <"$_e_key.next" 2>/dev/null)"
  if [ ! -s "$_e_key.next" ] || [ "$_e_next_new" = "$_e_next" ]; then
    __fail "The renewal did not pre-generate a new next key"
    return 1
  fi
  _assertexists "$_e_dir/$TestingDomain.pfx" || return
  if [ "$_e_p8" ]; then
    _assertexists "$_e_dir/$TestingDomain.pkcs8" || return
    _assertcmd "openssl pkey -in $_e_dir/$TestingDomain.pkcs8 -passin pass:test8 -noout" || return
    _assertcmd "( ! openssl pkey -in $_e_dir/$TestingDomain.pkcs8 -passin pass:wrong -noout )" || return
  fi

  _revoke_domain "$TestingDomain" --ecc || return
}

le_test_standandalone_renew_idn_v2() {
  _skip_unless TEST_IDN && return 0
  lehome="$DEFAULT_HOME"
  _need_domain || return

  _test_idn="$TestingIDNDomain"
  #the default key type is ECC, so the cert lands in the _ecc directory
  _idn_dir="$lehome/$_test_idn$ECC_SUFFIX"
  _clean_domain "$_test_idn"
  _mk_certdir
  _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue -d $_test_idn --standalone $(_install_args_old)" ||  return
  _assert_installed "$_idn_dir" "$_test_idn" || return
  _revoke_domain "$_test_idn" "" clean || return
  _mk_certdir

  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --renew --server \"$TEST_ACME_Server\" -d $_test_idn --force" ||  return
  _assertcert "$_idn_dir/$_test_idn.cer" "$(idn $_test_idn)" "$CA_ECDSA" || return
  _assertcert "$_idn_dir/ca.cer" "$CA_ECDSA" || return
  _assert_installed "$_idn_dir" "$_test_idn" || return
  _revoke_domain "$_test_idn" || return
  rm -rf "$certdir"
}


#mode leftover-check syntax-check
#--nginx / --apache mode: issue and renew, and after each the web server
#config must be restored: the leftover check must find nothing.
_webserver_mode_test() {
  _clean_domain "$TestingDomain"
  _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\" --issue -d $TestingDomain $1" || return
  if eval "$2" ; then
    __fail "The $1 config was not restored after issuance."
    return 1
  fi

  sleep 5
  _assertcmd "$lehome/$PROJECT_ENTRY --renew --server \"$TEST_ACME_Server\" -d $TestingDomain --force" || return
  if eval "$2" ; then
    __fail "The $1 config was not restored after renewal."
    return 1
  fi

  _assertcmd "$3" || return
}

#test the --nginx mode: the workflow prepares a server block with an
#aaPanel/BT style "location ^~ /" proxy block, which shadows plain regex
#locations, see https://github.com/acmesh-official/acme.sh/issues/6125
le_test_nginx() {
  _skip_unless TEST_NGINX && return 0
  lehome="$DEFAULT_HOME"
  _need_domain || return

  if ! command -v nginx >/dev/null 2>&1; then
    __fail "nginx is not installed."
    return 1
  fi

  #the injected challenge location must be removed
  _webserver_mode_test --nginx 'grep -r "ACME_NGINX_START" /etc/nginx/' "nginx -t"
}


#test the --apache mode: acme.sh appends a global Alias for the challenge
#dir to the main Apache config and must restore the config afterwards
le_test_apache() {
  _skip_unless TEST_APACHE && return 0
  lehome="$DEFAULT_HOME"
  _need_domain || return

  _apachectl="apachectl"
  if ! command -v apachectl >/dev/null 2>&1; then
    _apachectl="apache2ctl"
    if ! command -v apache2ctl >/dev/null 2>&1; then
      __fail "apachectl/apache2ctl is not installed."
      return 1
    fi
  fi

  _apacheconf="$($_apachectl -V | grep SERVER_CONFIG_FILE= | cut -d = -f 2 | tr -d '"')"
  case "$_apacheconf" in
    /*) ;;
    *) _apacheconf="$($_apachectl -V | grep HTTPD_ROOT= | cut -d = -f 2 | tr -d '"')/$_apacheconf" ;;
  esac
  if [ ! -f "$_apacheconf" ]; then
    __fail "Cannot find the Apache config file."
    return 1
  fi

  #the appended Alias must be removed from the config
  _webserver_mode_test --apache 'grep "acme-challenge" "$_apacheconf"' "$_apachectl -t"
}


le_test_dnsapi() {
  _skip_unless TEST_DNS && return 0
  _debug "$dnsapi"
  api=$TEST_DNS
  _debug api "$api"
  if [ "$NO_HMAC_CASES" = "1" ] && [ "$api" = "dns_aws" ]; then
    _info "Skipped for NO_HMAC_CASES"
    return 0
  fi

  d_sleep=$TEST_DNS_SLEEP

  if [ "$TEST_DNS_NO_WILDCARD" != "1" ]; then
    (
    _info "Testing wildcard domain. "
    _info "TestingDomain" "$TestingDomain"
    lehome="$DEFAULT_HOME"
    _clean_domain "$TestingDomain"

    _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue -d \"$TestingDomain\" -d \"*.$TestingDomain\" --dns $api --dnssleep \"$d_sleep\" " ||  return

    _assertcmd "$lehome/$PROJECT_ENTRY --deactivate -d \"$TestingDomain\" >/dev/null 2>&1"

    if [ -z "$NO_REVOKE" ]; then
      sleep 5
      _assertcmd "$lehome/$PROJECT_ENTRY --revoke -d $TestingDomain" ||  return
      rm -f $lehome/${TestingDomain}*/$TestingDomain.key
      rm -f $lehome/${TestingDomain}*/$TestingDomain.csr
    fi
    ) || return
  else
    (
    _info "Testing normal domain. "
    _info "TestingDomain" "$TestingDomain"

    lehome="$DEFAULT_HOME"
    rm -rf "$lehome/$TestingDomain"

    if [ -z "$TEST_DNS_NO_SUBDOMAIN" ]; then
      _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue -d \"$TestingDomain\" -d \"www.$TestingDomain\" --dns $api --dnssleep \"$d_sleep\" " ||  return
    else
      _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue -d \"$TestingDomain\" --dns $api --dnssleep \"$d_sleep\" " ||  return
    fi
    _assertcmd "$lehome/$PROJECT_ENTRY --deactivate -d \"$TestingDomain\" >/dev/null 2>&1"

    if [ -z "$NO_REVOKE" ]; then
      sleep 5
      _assertcmd "$lehome/$PROJECT_ENTRY --revoke -d $TestingDomain" ||  return
    fi
    ) || return 
  fi

  #add a txt record to a subdomain not "_acme-challenge"
  (
    #clear the env and try to use the api again
    if [ "$TokenName1" ]; then
      unset $TokenName1
    fi
    if [ "$TokenName2" ]; then
      unset $TokenName2
    fi
    if [ "$TokenName3" ]; then
      unset $TokenName3
    fi
    if [ "$TokenName4" ]; then
      unset $TokenName4
    fi
    if [ "$TokenName5" ]; then
      unset $TokenName5
    fi

     . $lehome/$PROJECT_ENTRY >/dev/null
     . $lehome/$_SUB_FOLDER_DNSAPI/${api}.sh
     _initpath $TestingDomain
     addcommand="${api}_add"
     rmcommand="${api}_rm"
     random_string="$(date -u "+%s")"
     record_content="acmeTestTxtRecord_${random_string}_acmeTestTxtRcd"
     _assertcmd "$addcommand acmetestXyzRandomName.$TestingDomain $record_content"  ||  return
     _assertcmd "$rmcommand  acmetestXyzRandomName.$TestingDomain $record_content"  ||  return
  ) || return

}


#Answer a dns-01 challenge through pebble-challtestsrv. The host needs a
#trailing dot, see cmd/pebble-challtestsrv/README.md in the pebble repo.
_dm_set_txt() {
  curl -s -o /dev/null -d "{\"host\":\"$1.\",\"value\":\"$2\"}" "$_dm_challtestsrv/set-txt"
}

_dm_clear_txt() {
  curl -s -o /dev/null -d "{\"host\":\"$1.\"}" "$_dm_challtestsrv/clear-txt"
}

#Run one dns manual mode invocation and leave its exit code in _dm_got.
_dm_exec() {
  printf "%s" "$*"
  eval "$* >cmd.log 2>&1"
  _dm_got="$?"
}

#Require the exit code $1 from the invocation _dm_exec just ran. The first
#invocation of every issue or renew prints the TXT record and exits with
#CODE_DNS_MANUAL (3), so _assertcmd, which expects 0, cannot drive it.
_dm_check() {
  if [ "$_dm_got" = "$1" ]; then
    __ok ""
    return 0
  fi
  __fail "exit $_dm_got, wanted $1"
  cat cmd.log >&2
  return 1
}

_dm_run() {
  _dm_want="$1"
  shift
  _dm_exec "$@"
  _dm_check "$_dm_want"
}

#Read what the first invocation asked the user to add. The lines are
#"Domain: '_acme-challenge.example.com'" and "TXT value: '...'". The quoted
#value is wrapped in colour escapes even though stdout is a file, because
#ACME_FORCE_COLOR is exported for the CI logs, so strip every escape
#sequence first. The ESC byte goes into the sed pattern literally: "\033"
#inside a bracket expression is not portable.
_dm_strip_colour() {
  _dm_esc="$(printf '\033')"
  sed "s/$_dm_esc\[[0-9;]*m//g"
}

_dm_txt_domain() {
  _dm_strip_colour <cmd.log | sed -n "s/.*Domain: '\([^']*\)'.*/\1/p" | _head_n 1
}

_dm_txt_value() {
  _dm_strip_colour <cmd.log | sed -n "s/.*TXT value: '\([^']*\)'.*/\1/p" | _head_n 1
}

#True when the invocation _dm_exec just ran found its new order already
#ready, because Pebble handed it the valid authorization of an earlier one.
_dm_authz_reused() {
  _dm_strip_colour <cmd.log | grep "is already verified, skipping dns-01" >/dev/null
}

#dns manual mode is a two invocation flow that resumes from the domain conf.
#The conf still carries Le_LinkOrder and Le_LinkCert from the previous
#certificate, and before acme.sh 7237 the second invocation of a renewal
#polled that old order and wrote the old certificate again, while a first
#issuance died on "could not get order link location header" because the
#finalize answer of a still processing order has no Location header
#(issue 7105). Pebble finalizes asynchronously, so it hits both paths, and
#pebble-challtestsrv answers the dns-01 challenge from the TXT record, so
#the flow really is two invocations rather than one collapsed run.
le_test_dns_manual_renew() {
  lehome="$DEFAULT_HOME"

  #opt-in: needs pebble-challtestsrv, which only the PebbleStrict job runs
  _skip_unless TEST_DNS_MANUAL && return 0
  _dm_challtestsrv="${TEST_CHALLTESTSRV:-http://localhost:8055}"

  _dm_flag="--yes-I-know-dns-manual-mode-enough-go-ahead-please"
  #Pebble reuses a valid authorization of the account in a new order 50% of
  #the time by default (PEBBLE_AUTHZREUSE), and a reused one leaves nothing
  #for the TXT record to answer. The PebbleStrict job runs Pebble with
  #PEBBLE_AUTHZREUSE=0, so nearly every order here carries a pending dns-01
  #challenge (the renewal below handles the rest). The name is one no other
  #case validates, so the authorizations the earlier cases leave behind for
  #$TestingDomain cannot leak in either; challtestsrv answers the dns-01
  #lookup for any name.
  _dm_domain="dnsmanual.$TestingDomain"
  #the default key type is ECC, so the cert lands in the _ecc directory
  _dm_cert="$lehome/$_dm_domain$ECC_SUFFIX/$_dm_domain.cer"
  rm -rf "$lehome/$_dm_domain"
  rm -rf "$lehome/$_dm_domain$ECC_SUFFIX"

  #first issuance: print the record, add it, resume
  _dm_run 3 "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\" --issue -d \"$_dm_domain\" --dns $_dm_flag" || return
  _dm_host="$(_dm_txt_domain)"
  _dm_txt="$(_dm_txt_value)"
  _debug "_dm_host" "$_dm_host"
  _debug "_dm_txt" "$_dm_txt"
  if [ -z "$_dm_host" ] || [ -z "$_dm_txt" ]; then
    __fail "no TXT record printed"
    cat cmd.log >&2
    return 1
  fi
  _dm_set_txt "$_dm_host" "$_dm_txt"
  _dm_run 0 "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\" --renew -d \"$_dm_domain\" $_dm_flag" || return
  _dm_clear_txt "$_dm_host"
  _assertexists "$_dm_cert" || return

  #renewal: the second invocation must poll the order this renewal created.
  #PEBBLE_AUTHZREUSE=0 still reuses one time in 100: Pebble makes a new
  #authorization only when rand.Intn(100) > the percent (wfe/wfe.go), and
  #rand.Intn(100) can return 0. The reused authorization makes the order
  #ready, so the first invocation renews in one go and exits 0. That is
  #correct, but it skips the path under test, so renew again on a new order.
  _dm_renew="$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\" --renew --force -d \"$_dm_domain\" $_dm_flag"
  _dm_try=1
  while [ "$_dm_try" -le 3 ]; do
    #the cert this renewal must replace; a reused authorization replaces it too
    _dm_serial_1="$(openssl x509 -in "$_dm_cert" -noout -serial)"
    _debug "_dm_serial_1" "$_dm_serial_1"
    _dm_exec "$_dm_renew"
    if [ "$_dm_got" != "0" ] || ! _dm_authz_reused; then
      break
    fi
    printf "\n"
    _info "Pebble reused the authorization, renewing again on a new order"
    _dm_try="$(_math "$_dm_try" + 1)"
  done
  _dm_check 3 || return
  _dm_host="$(_dm_txt_domain)"
  _dm_txt="$(_dm_txt_value)"
  _debug "_dm_txt" "$_dm_txt"
  if [ -z "$_dm_host" ] || [ -z "$_dm_txt" ]; then
    __fail "no TXT record printed on renewal"
    cat cmd.log >&2
    return 1
  fi
  _dm_set_txt "$_dm_host" "$_dm_txt"
  _dm_run 0 "$_dm_renew" || return
  _dm_clear_txt "$_dm_host"
  _dm_serial_2="$(openssl x509 -in "$_dm_cert" -noout -serial)"
  _debug "_dm_serial_2" "$_dm_serial_2"

  _dm_verdict="renewed"
  if [ -z "$_dm_serial_2" ] || [ "$_dm_serial_2" = "$_dm_serial_1" ]; then
    _dm_verdict="stale"
  fi
  _assertText "renewed" "$_dm_verdict" || return
}


#IP certs, http-01 (--standalone) and tls-alpn-01 (--alpn) on the same IP
le_test_standandalone_ipcert() {
  _skip_if QUICK_TEST && return 0
  _skip_unless TEST_IPCERT && return 0
  lehome="$DEFAULT_HOME"
  _need_domain || return

  for _ip_mode in --standalone --alpn; do
    _clean_domain "$TestingDomain"
    _assertcmd "$lehome/$PROJECT_ENTRY --server \"$TEST_ACME_Server\"  --issue -d $TestingDomain $_ip_mode" ||  return
    _revoke_domain "$TestingDomain" || return
  done
}


#pid
#Reap a child of this shell, ending it with SIGHUP first if it still runs,
#and set _ss_sig to the number of the signal that ended it, or "exit:N".
#A zombie ignores the SIGHUP and keeps the status it died with.
_ss_reap() {
  if kill -0 "$1" 2>/dev/null; then
    kill -s HUP "$1" 2>/dev/null
  fi
  wait "$1" 2>/dev/null
  _ss_st="$?"
  #128+N in most shells, 256+N in ksh93
  if [ "$_ss_st" -gt 256 ]; then
    _ss_sig="$((_ss_st - 256))"
  elif [ "$_ss_st" -gt 128 ]; then
    _ss_sig="$((_ss_st - 128))"
  else
    _ss_sig="exit:$_ss_st"
  fi
}

le_test_stopserver() {
  # _stopserver must also end a standalone server that ignores SIGTERM:
  # socat on HardenedBSD can start with SIGTERM blocked, then keeps port 80
  # and the next --issue fails with "port 80 is already used".
  # The signal that ended a server tells who did it: 15 = the SIGTERM of
  # _stopserver, 9 = its SIGKILL, 1 = the SIGHUP of _ss_reap (left running).
  unset _serverproc_v6 _SOCAT_ERR

  # a server that exits on SIGTERM
  sleep 60 &
  _ss_plain="$!"
  $lehome/$PROJECT_ENTRY _stopserver "$_ss_plain"
  _ss_rc="$?"
  _ss_reap "$_ss_plain"
  _assertText "0" "$_ss_rc" || return
  _assertText "15" "$_ss_sig" || return

  # a server that ignores SIGTERM, plus a second (v6) one that does not;
  # started while this shell ignores SIGTERM, so it never has it unignored
  trap "" TERM
  sh -c 'trap "" TERM; exec sleep 60' &
  _ss_stubborn="$!"
  trap - TERM
  sleep 60 &
  _ss_normal="$!"
  sleep 1
  # the stubborn one must really ignore SIGTERM, or this tests nothing
  kill "$_ss_stubborn" 2>/dev/null
  sleep 1
  _ss_ignored=no
  if kill -0 "$_ss_stubborn" 2>/dev/null; then
    _ss_ignored=yes
  else
    _ss_reap "$_ss_stubborn"
    _ss_reap "$_ss_normal"
  fi
  _assertText "yes" "$_ss_ignored" || return
  _serverproc_v6="$_ss_normal" $lehome/$PROJECT_ENTRY _stopserver "$_ss_stubborn"
  _ss_rc="$?"
  _ss_reap "$_ss_stubborn"
  _ss_stubborn_sig="$_ss_sig"
  _ss_reap "$_ss_normal"
  _ss_normal_sig="$_ss_sig"
  _assertText "0" "$_ss_rc" || return
  _assertText "9" "$_ss_stubborn_sig" || return
  _assertText "15" "$_ss_normal_sig" || return

  # only a v6 server, no first pid
  sleep 60 &
  _ss_v6only="$!"
  _serverproc_v6="$_ss_v6only" $lehome/$PROJECT_ENTRY _stopserver ""
  _ss_rc="$?"
  _ss_reap "$_ss_v6only"
  _assertText "0" "$_ss_rc" || return
  _assertText "15" "$_ss_sig" || return

  # the socat error file is removed
  _ss_errfile="$(pwd)/stopserver.socat.err"
  echo "socat err" >"$_ss_errfile"
  _SOCAT_ERR="$_ss_errfile" $lehome/$PROJECT_ENTRY _stopserver ""
  _ss_rc="$?"
  _ss_errleft=no
  if [ -e "$_ss_errfile" ]; then
    _ss_errleft=yes
    rm -f "$_ss_errfile"
  fi
  _assertText "0" "$_ss_rc" || return
  _assertText "no" "$_ss_errleft" || return

  # no pid at all must be a quick no-op
  _assertcmd "$lehome/$PROJECT_ENTRY _stopserver ''" || return
}

le_test_killserverprocs() {
  # The exact signal sequence of _stopserver/_killserverprocs, with kill and
  # sleep mocked: no real process gets a signal and no time passes.
  # Only new function names are defined here: ksh93 keeps calling the old
  # definition of a function redefined in this (virtual) subshell.
  unset _serverproc_v6 _SOCAT_ERR
  eval "$(sed -n '/^_stopserver() {$/,/^}$/p;/^_killserverprocs() {$/,/^}$/p' "$lehome/$PROJECT_ENTRY")"
  _kt_errlog="$(pwd)/killserverprocs.err"
  # _kt_set live term_survivors kill_survivors [gone_after_n_sleeps]
  _kt_set() {
    _kt_trace=""
    _kt_ticks=0
    _kt_live="$1"
    _kt_term_survivors="$2"
    _kt_kill_survivors="$3"
    _kt_gone_at="$4"
  }
  # true if $1 is in _kt_live
  _kt_has() {
    for _kt_p in $_kt_live; do
      if [ "$_kt_p" = "$1" ]; then
        return 0
      fi
    done
    return 1
  }
  sleep() {
    _kt_trace="${_kt_trace}sleep $*|"
    _kt_ticks=$((_kt_ticks + 1))
    # a loop that never ends must not spin forever: the trace check fails it
    if [ "$_kt_ticks" = "$_kt_gone_at" ] || [ "$_kt_ticks" -gt 20 ]; then
      _kt_live=""
    fi
  }
  # SIGTERM leaves the pids in _kt_term_survivors alive, SIGKILL those in
  # _kt_kill_survivors; like the real kill it fails for a pid that is gone
  kill() {
    _kt_trace="${_kt_trace}kill $*|"
    if [ "$1" = "-0" ]; then
      _kt_has "$2"
      return
    fi
    _kt_new="$_kt_term_survivors"
    if [ "$1" = "-9" ]; then
      _kt_new="$_kt_kill_survivors"
      shift
    fi
    _kt_rc=0
    for _kt_q in "$@"; do
      if ! _kt_has "$_kt_q"; then
        _kt_rc=1
      fi
    done
    _kt_live="$_kt_new"
    return "$_kt_rc"
  }
  # _kt_reported: whether the error log names 41001 as not stoppable
  _kt_check_err() {
    _kt_errtext="$(cat "$_kt_errlog")"
    rm -f "$_kt_errlog"
    _kt_reported=no
    case "$_kt_errtext" in
    *"Can not stop the server process: 41001"*)
      _kt_reported=yes
      ;;
    esac
  }

  # the mocks must be the ones called, before any number is used as a pid
  _kt_set "" "" ""
  kill -0 le-test-mock-canary 2>/dev/null
  sleep 0
  _assertText "kill -0 le-test-mock-canary|sleep 0|" "$_kt_trace" || return

  # pids that are not positive decimal numbers are never signaled:
  # "kill 0" / "kill -1" would hit the whole process group / every process
  _kt_set "0 00 -1 abc 12x" "0 00 -1 abc 12x" "0 00 -1 abc 12x"
  _killserverprocs 0 00 -1 abc 12x ""
  _assertText "0" "$?" || return
  _assertText "" "$_kt_trace" || return
  # one pid argument is one pid: no word splitting, no pathname expansion
  _kt_set "41001 41002" "41001 41002" "41001 41002"
  _serverproc_v6="*"
  _stopserver "41001 41002"
  _assertText "0" "$?" || return
  _assertText "" "$_kt_trace" || return
  _assertText "" "$_serverproc_v6" || return

  # both exit on SIGTERM: one probe each, no sleep, no SIGKILL
  _kt_set "41001 41002" "" ""
  _serverproc_v6="41002"
  _stopserver 41001
  _assertText "0" "$?" || return
  _assertText "" "$_serverproc_v6" || return
  _assertText "kill 41001 41002|kill -0 41001|kill -0 41002|" "$_kt_trace" || return

  # already gone: the failing SIGTERM is fine
  _kt_set "" "" ""
  _killserverprocs 41001
  _assertText "0" "$?" || return
  _assertText "kill 41001|kill -0 41001|" "$_kt_trace" || return

  # gone in the 5th second after SIGTERM: no SIGKILL
  _kt_set "41001" "41001" "41001" 5
  _killserverprocs 41001
  _assertText "0" "$?" || return
  _assertText "kill 41001|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|" "$_kt_trace" || return

  # 41001 ignores SIGTERM: SIGKILL after 5 one-second waits, to it only
  _kt_set "41001 41002" "41001" ""
  _killserverprocs 41001 41002
  _assertText "0" "$?" || return
  _assertText "kill 41001 41002|kill -0 41001|kill -0 41002|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|kill -9 41001|sleep 1|kill -0 41001|" "$_kt_trace" || return

  _kt_long="kill 41001|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|kill -9 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|sleep 1|kill -0 41001|"
  # gone in the 3rd second after SIGKILL: still a success
  _kt_set "41001" "41001" "41001" 8
  _killserverprocs 41001 2>"$_kt_errlog"
  _assertText "0" "$?" || return
  _kt_check_err
  _assertText "no" "$_kt_reported" || return
  _assertText "$_kt_long" "$_kt_trace" || return

  # still there 3s after SIGKILL: report it, and _stopserver returns 1
  _kt_set "41001" "41001" "41001"
  _stopserver 41001 2>"$_kt_errlog"
  _assertText "1" "$?" || return
  _kt_check_err
  _assertText "yes" "$_kt_reported" || return
  _assertText "$_kt_long" "$_kt_trace" || return
}

#The helpers of the live cases, offline: the domain guard, the skip flags,
#the install options and a preferred chain through the eval of _assertcmd,
#and what _revoke_domain runs and removes.
_sh_harness_helpers() {
  _hh_rc=0
  ( TestingDomain="example.com"; _need_domain ) >/dev/null 2>&1 || _hh_rc="$?"
  _assertText "0" "$_hh_rc" || return
  _hh_rc=0
  ( TestingDomain=""; _need_domain ) >/dev/null 2>&1 || _hh_rc="$?"
  _assertText "1" "$_hh_rc" || return

  #a value with quotes and a command must not run in the eval
  _hh_home="$(_kl_tmphome)"
  [ "$_hh_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _hh_flag='x";touch "'"$_hh_home/mark"'";#'
  _hh_got=""
  for _hh_v in "$_hh_flag" ""; do
    _hh_flag="$_hh_v"
    if _skip_if _hh_flag >/dev/null 2>&1; then _hh_got="${_hh_got}Y"; else _hh_got="${_hh_got}N"; fi
    if _skip_unless _hh_flag >/dev/null 2>&1; then _hh_got="${_hh_got}Y"; else _hh_got="${_hh_got}N"; fi
  done
  _assertText "YNNY" "$_hh_got" || return
  _assertnotexists "$_hh_home/mark" || return

  (
    cd "$_hh_home" || exit 1
    _mk_certdir
    _hh_dump() {
      for _hh_a in "$@"; do
        printf '[%s]\n' "$_hh_a"
      done
    }
    TEST_PREFERRED_CHAIN="(STAGING) Pretend Pear X1"
    _san_chain="--preferred-chain \"$TEST_PREFERRED_CHAIN\""
    _assertcmd "_hh_dump $_san_chain $(_install_args_old)" || exit 1
    _assertText "$(printf '[%s]\n' --preferred-chain "$TEST_PREFERRED_CHAIN" --certpath "$cert" --keypath "$key" --capath "$ca" --reloadcmd 'echo this is reload' --fullchainpath "$full")" "$(cat cmd.log)" || exit 1
    _assertcmd "_hh_dump $(_install_args_new)" || exit 1
    _assertText "$(printf '[%s]\n' --cert-file "$cert" --key-file "$key" --ca-file "$ca" --reloadcmd 'echo this is reload' --fullchain-file "$full")" "$(cat cmd.log)" || exit 1
  ) || return

  #_revoke_domain against a stub acme.sh that logs its arguments
  (
    lehome="$_hh_home/home"
    mkdir -p "$lehome/a.test" "$lehome/b.test_ecc" || exit 1
    printf '%s\n' '#!/usr/bin/env sh' 'echo "$*" >>"$(dirname "$0")/calls.log"' >"$lehome/$PROJECT_ENTRY"
    chmod +x "$lehome/$PROJECT_ENTRY"
    #shorter waits; a no-op would let the poll loop of _assertcmd time out
    sleep() { command sleep 1; }
    for _hh_f in a.test/a.test.key a.test/a.test.csr b.test_ecc/b.test.key b.test_ecc/b.test.csr b.test_ecc/b.test.key.next; do
      echo x >"$lehome/$_hh_f"
    done
    NO_REVOKE=1 _revoke_domain b.test --ecc clean || exit 1
    _assertnotexists "$lehome/calls.log" || exit 1
    _assertexists "$lehome/b.test_ecc/b.test.key" || exit 1
    NO_REVOKE="" _revoke_domain b.test --ecc || exit 1
    _assertexists "$lehome/b.test_ecc/b.test.key" || exit 1
    NO_REVOKE="" _revoke_domain b.test --ecc clean || exit 1
    _assertnotexists "$lehome/b.test_ecc/b.test.key" || exit 1
    _assertnotexists "$lehome/b.test_ecc/b.test.csr" || exit 1
    _assertexists "$lehome/b.test_ecc/b.test.key.next" || exit 1
    NO_REVOKE="" _revoke_domain a.test "" clean || exit 1
    _assertnotexists "$lehome/a.test/a.test.key" || exit 1
    _assertText "$(printf '%s\n' '--revoke -d b.test --ecc' '--revoke -d b.test --ecc' '--revoke -d a.test')" "$(sed 's/ *$//' "$lehome/calls.log")" || exit 1
  ) || return
}

#_zerossl_eab_err: the error text of a refused ZeroSSL EAB request, empty
#for a success
_sh_zerossl_eab_err() {
  _zee_refused='{"success":false,"error":{"code":2905,"type":"too_many_eab_credentials_created_for_user","info":"You have created too many EAB credentials over the course of the last 30 days."}}'
  _assertText "You have created too many EAB credentials over the course of the last 30 days." "$(printf "%s\n" "$_zee_refused" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
  _zee_spaced='{"success": false, "error": {"code": 2905, "type": "too_many", "info": "Spaced info."}}'
  _assertText "Spaced info." "$(printf "%s\n" "$_zee_spaced" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
  _zee_noinfo='{"success":false,"error":{"code":2900,"type":"other_error"}}'
  _assertText "other_error" "$(printf "%s\n" "$_zee_noinfo" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
  #the real answer for an address whose domain has no mail records
  _zee_badmail='{"success":false,"error":{"code":2901,"type":"invalid_email","info":null}}'
  _assertText "invalid_email. Use an address whose domain can receive mail: $PROJECT_ENTRY --register-account -m my@example.com" "$(printf "%s\n" "$_zee_badmail" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
  _zee_badmail_info='{"success":false,"error":{"code":2901,"type":"invalid_email","info":"Bad address"}}'
  _assertText "Bad address. Use an address whose domain can receive mail: $PROJECT_ENTRY --register-account -m my@example.com" "$(printf "%s\n" "$_zee_badmail_info" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
  _zee_ok='{"success":true,"eab_kid":"kid123","eab_hmac_key":"hmac456"}'
  _assertText "" "$(printf "%s\n" "$_zee_ok" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
  _assertText "" "$(printf "%s\n" "" | $lehome/$PROJECT_ENTRY _zerossl_eab_err)" || return
}

#_regAccount names the address of a refused EAB request: the first one
#of a list, the one it posts
_sh_zerossl_eab_register() {
  _zer_home="$(_kl_tmphome)"
  [ "$_zer_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  #The stderr goes to a file, not into $(...): ksh93 (illumos /bin/sh)
  #loses the stderr of a subshell captured with 2>&1 in a command substitution.
  #Only names letest.sh does not define are stubbed (ksh93 keeps calling the
  #old definition of a function redefined in a virtual subshell), so _info
  #is not stubbed and stdout is dropped instead.
  (
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _initpath() { :; }
    _initAPI() { :; }
    _calcjwk() { :; }
    _readcaconf() { :; }
    _post() {
      [ "$1" = "email=first@example.com" ] || return 1
      printf '%s\n' '{"success":false,"error":{"code":2901,"type":"invalid_email","info":null}}'
    }
    CA_DIR="$_zer_home"
    ACCOUNT_KEY_PATH="$lehome/$PROJECT_ENTRY"
    ACME_DIRECTORY="$CA_ZEROSSL"
    ACCOUNT_EMAIL="first@example.com,second@example.com"
    CA_EMAIL=""
    DEBUG=""
    LOG_FILE=""
    SYS_LOG=""
    NO_TIMESTAMP=1
    ACME_NO_COLOR=1
    ACME_FORCE_COLOR=""
    _regAccount 2048 >/dev/null
    echo "status=$?" >&2
  ) 2>"$_zer_home/out"
  _assertText "ZeroSSL refused to create EAB credentials for first@example.com: invalid_email. Use an address whose domain can receive mail: $PROJECT_ENTRY --register-account -m my@example.com
status=1" "$(cat "$_zer_home/out")" || return
}
le_test_shell() {

  _assertText "1648800633" "$($lehome/$PROJECT_ENTRY _date2time "2022-04-01T08:10:33Z")"  ||  return
  _assertText "1648800633" "$($lehome/$PROJECT_ENTRY _date2time "2022-04-01 08:10:33")"   ||  return
  # A quote in the input must never execute code in the python fallback.
  # Some date(1) implementations leniently parse the leading date and ignore
  # the trailing garbage, so assert only that no injected command ran (the
  # output must not contain the marker), which holds on every platform.
  _inj_out="$($lehome/$PROJECT_ENTRY _date2time '2022-04-01T08:10:33Z"); import os; os.system("echo INJECTED")#' 2>/dev/null)"
  _inj_verdict=clean
  case "$_inj_out" in
  *INJECTED*) _inj_verdict=dirty ;;
  esac
  _assertText "clean" "$_inj_verdict"  ||  return
  _assertText "2022-04-01T08:10:33Z" "$($lehome/$PROJECT_ENTRY _time2str "1648800633")"   ||  return
  _assertText "ABC" "$(echo abc | tr [a-z] [A-Z])"   ||  return
  _assertText "ABC" "$(echo abc | tr '[a-z]' '[A-Z]')"   ||  return
  _assertText "ABC" "$(echo "abc" | $lehome/$PROJECT_ENTRY _upper_case)"  ||  return
  _assertText "abc" "$(echo "ABC" | $lehome/$PROJECT_ENTRY _lower_case)"  ||  return

  # issue #968: on shells without egrep, _egrep_o falls back to a BRE sed
  # expression where a bare "\{" is an interval operator and aborts (GNU sed
  # "Invalid content of \{\}", Solaris sed "command garbled"), so the
  # challenge-status-invalid path extracts an empty error object and the CA's
  # failure reason is lost. A "[{]" bracket expression is an unambiguous
  # literal brace in both BRE (sed fallback) and ERE (egrep), unlike a bare
  # "{" (an interval operator in ERE) or an escaped "\{" (an interval in BRE).
  _errjson968='{"type":"dns-01","status":"invalid","error":{"type":"urn:ietf:params:acme:error:unauthorized","detail":"Incorrect TXT record","status":403},"url":"https://acme/chall/1"}'
  _errobj968="$(echo "$_errjson968" | $lehome/$PROJECT_ENTRY _egrep_o '"error":[{][^}]*')"
  _errdetail968="$(echo "$_errobj968" | $lehome/$PROJECT_ENTRY _egrep_o '"detail": *"[^"]*' | cut -d '"' -f 4)"
  _assertText "Incorrect TXT record" "$_errdetail968"  ||  return

  #Every _sh_* function of this file is an offline test of one acme.sh
  #helper. Each runs in a subshell, the isolation it had as a case of its own.
  _sh_list="$(grep '^_sh_[A-Za-z0-9_]*()' "$FILE_NAME" | cut -d '(' -f 1)"
  if [ -z "$_sh_list" ]; then
    __fail "No _sh_ tests found in $FILE_NAME"
    return 1
  fi
  for _sh_t in $_sh_list; do
    _info "shell: $_sh_t"
    ( $_sh_t ) || return
  done
}

le_test_default_account_key_type() {
  lehome="$DEFAULT_HOME"
  if ! grep '^DEFAULT_ACCOUNT_KEY_LENGTH=ec-384$' "$lehome/$PROJECT_ENTRY" >/dev/null; then
    _info "Skipped, this acme.sh branch does not default to ec-384 account keys"
    return 0
  fi
  _dak_home="$(_kl_tmphome)"
  [ "$_dak_home" ] || { __fail "Cannot create a temp dir."; return 1; }

  _dak_ca="https://ca.invalid/directory"

  for _dak_case in default explicit; do
    _dak_cfg="$_dak_home/$_dak_case"
    mkdir -p "$_dak_cfg" || return 1
    _dak_expected=secp384r1
    set --
    if [ "$_dak_case" = explicit ]; then
      _dak_expected=secp521r1
      set -- --accountkeylength ec-521
    fi
    if ! CA_HOME="" CA_CONF="" ACCOUNT_CONF_PATH="" ACCOUNT_KEY_PATH="" ACME_OPENSSL_BIN=openssl \
      "$lehome/$PROJECT_ENTRY" --create-account-key --home "$_dak_cfg" --config-home "$_dak_cfg" \
      --server "$_dak_ca" "$@"; then
      __fail "Could not create the $_dak_case account key."
      return 1
    fi
    _dak_key="$_dak_cfg/ca/ca.invalid/directory/account.key"
    _dak_type="$(openssl pkey -in "$_dak_key" -pubout | openssl asn1parse | sed -n 's/^.*prim: OBJECT *://p' | sed -n '$p')"
    _assertText "$_dak_expected" "$_dak_type" || return
  done

  #An existing P-521 key remains in use when the option is omitted.
  _dak_existing="$(openssl dgst -sha256 <"$_dak_key")" || return 1
  CA_HOME="" CA_CONF="" ACCOUNT_CONF_PATH="" ACCOUNT_KEY_PATH="" ACME_OPENSSL_BIN=openssl \
    "$lehome/$PROJECT_ENTRY" --create-account-key --home "$_dak_cfg" --config-home "$_dak_cfg" \
    --server "$_dak_ca" || return 1
  _assertText "$_dak_existing" "$(openssl dgst -sha256 <"$_dak_key")"
}

#[openssl]
#True, after a note, when this acme.sh has no ML-DSA keys, or with "openssl"
#also when the OpenSSL in use cannot make one: the caller skips the case.
_mldsa_unsupported() {
  if ! "$lehome/$PROJECT_ENTRY" --help | grep 'mldsa-44' >/dev/null; then
    _info "Skipped, acme.sh does not support ML-DSA in this branch"
    return 0
  fi
  if [ "$1" = "openssl" ] && ! openssl genpkey -algorithm ML-DSA-44 >/dev/null 2>&1; then
    _info "Skipped, OpenSSL does not support ML-DSA"
    return 0
  fi
  return 1
}

le_test_mldsa_account_key() {
  lehome="$DEFAULT_HOME"
  _mldsa_unsupported openssl && return 0
  _mak_home="$(_kl_tmphome)"
  [ "$_mak_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _mak_ca="https://ca.invalid/directory"
  _mak_message="$_mak_home/jws-input"
  _mak_spki="$_mak_home/spki.der"
  _mak_signature="$_mak_home/signature"

  for _mak_bits in 44 65 87; do
    # RFC 9964 sec 5, Table 1: public key and signature sizes in bytes.
    case "$_mak_bits" in
      44) _mak_pub_len=1312; _mak_sig_len=2420 ;;
      65) _mak_pub_len=1952; _mak_sig_len=3309 ;;
      87) _mak_pub_len=2592; _mak_sig_len=4627 ;;
    esac
    _mak_alg="ML-DSA-$_mak_bits"
    _mak_cfg="$_mak_home/account-$_mak_bits"
    mkdir -p "$_mak_cfg" || return 1
    _mak_key="$_mak_cfg/ML-DSA account.key"
    if ! CA_HOME="" CA_CONF="" ACCOUNT_CONF_PATH="" ACCOUNT_KEY_PATH="" ACME_OPENSSL_BIN=openssl \
      "$lehome/$PROJECT_ENTRY" --create-account-key --accountkeylength "mldsa-$_mak_bits" \
      --home "$_mak_cfg" --config-home "$_mak_cfg" --server "$_mak_ca"; then
      __fail "Could not create $_mak_alg account key."
      return 1
    fi
    mv "$_mak_cfg/ca/ca.invalid/directory/account.key" "$_mak_key" || return 1

    openssl pkey -in "$_mak_key" -pubout -outform DER -out "$_mak_spki" || return 1
    _mak_pub="$( (tail -c "$_mak_pub_len" "$_mak_spki" 2>/dev/null || tail -"$_mak_pub_len"c "$_mak_spki") | _base64 "" | tr '/+' '_-' | tr -d '=')"
    _mak_header="$(
      set -- :
      . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
      _calcjwk "$_mak_key" >/dev/null || exit 1
      printf '%s\n' "$JWK_HEADER" | tr -d ' '
    )"
    _mak_expected='{"alg":"'"$_mak_alg"'","jwk":{"alg":"'"$_mak_alg"'","kty":"AKP","pub":"'"$_mak_pub"'"}}'
    if [ -z "$_mak_pub" ] || [ "$_mak_header" != "$_mak_expected" ]; then
      __fail "Incorrect $_mak_alg JWS header or public JWK."
      return 1
    fi

    _mak_protected="$(printf '{"alg":"%s"}' "$_mak_alg" | _base64 "" | tr '/+' '_-' | tr -d '=')"
    printf '%s.' "$_mak_protected" >"$_mak_message" || return 1
    _mak_signed="$(printf '%s.' "$_mak_protected" | "$lehome/$PROJECT_ENTRY" _sign "$_mak_key" sha256)" || return 1
    printf '%s' "$_mak_signed" | openssl base64 -d -A >"$_mak_signature" || return 1
    _assertText "$_mak_sig_len" "$(wc -c <"$_mak_signature" | tr -d ' ')" || return
    openssl pkeyutl -verify -rawin -inkey "$_mak_key" -in "$_mak_message" -sigfile "$_mak_signature" || return 1
  done

  _mak_shared_key="$_mak_home/shared.key"
  "$lehome/$PROJECT_ENTRY" _createkey mldsa-44 "$_mak_shared_key" || return 1
  _mak_shared_alg="$(openssl pkey -in "$_mak_shared_key" -pubout | openssl asn1parse | sed -n 's/^.*prim: OBJECT *://p')"
  _assertText ML-DSA-44 "$_mak_shared_alg" || return

  # A replaced key keeps the mode of the old key file.
  chmod 640 "$_mak_shared_key" || return 1
  "$lehome/$PROJECT_ENTRY" _createkey mldsa-65 "$_mak_shared_key" || return 1
  _mak_shared_alg="$(openssl pkey -in "$_mak_shared_key" -pubout | openssl asn1parse | sed -n 's/^.*prim: OBJECT *://p')"
  _assertText ML-DSA-65 "$_mak_shared_alg" || return
  _assertText "$_mak_shared_key" "$(find "$_mak_shared_key" -perm 640 -print)" || return

  # Signing still works when the external mktemp command is unavailable.
  _mak_tmp="$_mak_home/sign-tmp"
  mkdir -p "$_mak_tmp" || return 1
  if ! _mak_signed="$(
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _mktemp_secure() { return 1; }
    TMPDIR="$_mak_tmp" _sign "$_mak_key" sha256 <"$_mak_message"
  )"; then
    __fail "Could not sign an ML-DSA request without mktemp."
    return 1
  fi
  printf '%s' "$_mak_signed" | openssl base64 -d -A >"$_mak_signature" || return 1
  openssl pkeyutl -verify -rawin -inkey "$_mak_key" -in "$_mak_message" -sigfile "$_mak_signature" || return 1
  _assertText '' "$(find "$_mak_tmp" -type f -print)" || return

  # A failed PEM write must leave the destination and its directory intact.
  _mak_write_dir="$_mak_home/write-failure"
  mkdir -p "$_mak_write_dir" || return 1
  _mak_existing="$_mak_write_dir/existing.key"
  printf '%s\n' 'original key' >"$_mak_existing" || return 1
  (
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    printf() {
      case "${2-}" in
        '-----BEGIN PRIVATE KEY-----'*)
          command printf '%s\n' 'partial key'
          return 1
          ;;
      esac
      command printf "$@"
    }
    if _createkey mldsa-44 "$_mak_write_dir/new.key" >/dev/null 2>&1 ||
      _createkey mldsa-44 "$_mak_existing" >/dev/null 2>&1; then
      __fail "Unexpected success after a partial key write."
      exit 1
    fi
  ) || return 1
  _assertText 'original key' "$(cat "$_mak_existing")" || return
  _assertText "$_mak_existing" "$(find "$_mak_write_dir" -type f -print)" || return

  #POSIX mv treats a destination directory as a container.
  (
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    mv() {
      mkdir "$_mak_write_dir/new.key" || return 1
      command mv "$@"
    }
    if _createkey mldsa-44 "$_mak_write_dir/new.key" >/dev/null 2>&1; then
      __fail "Unexpected success after the key path became a directory."
      exit 1
    fi
  ) || return 1
  _assertText '' "$(find "$_mak_write_dir/new.key" -type f -print)" || return

  # RFC 9964 Appendix A.1 uses a 32-byte all-zero ML-DSA-44 seed.
  # This PKCS#8 fixture stores that seed using RFC 9881 sec 6.
  _mak_key="$_mak_home/ML-DSA account.key"
  printf '%s\n' '-----BEGIN PRIVATE KEY-----' \
    'MDQCAQAwCwYJYIZIAWUDBAMRBCKAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' \
    'AAAAAAAA' '-----END PRIVATE KEY-----' >"$_mak_key" || return 1
  _mak_thumbprint="$(
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _calcjwk "$_mak_key" >/dev/null || exit 1
    __calc_account_thumbprint
  )"
  _assertText 'T4xl70S7MT6Zeq6r9V9fPJGVn76wfnXJ21-gyo0Gu6o' "$_mak_thumbprint"
}

le_test_mldsa_domain_key() {
  lehome="$DEFAULT_HOME"
  _mldsa_unsupported openssl && return 0
  _mdk_home="$(_kl_tmphome)"
  [ "$_mdk_home" ] || { __fail "Cannot create a temp dir."; return 1; }

  for _mdk_bits in 44 65 87; do
    _mdk_domain="mldsa-$_mdk_bits.example.invalid"
    _mdk_type="mldsa-$_mdk_bits"
    _mdk_path="$_mdk_home/${_mdk_domain}_mldsa/$_mdk_domain"
    _mdk_key="$_mdk_path.key"
    _mdk_csr="$_mdk_path.csr"
    "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
      --create-domain-key --domain "$_mdk_domain" --keylength "$_mdk_type" || return
    if [ ! -s "$_mdk_key" ]; then
      __fail "Missing domain key in ML-DSA directory: $_mdk_key"
      return 1
    fi
    "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
      --create-csr --domain "$_mdk_domain" --mldsa || return

    openssl req -in "$_mdk_csr" -noout -verify -config /dev/null || return
    "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
      --create-csr --domain "$_mdk_domain" --keylength "$_mdk_type" || return
    _mdk_saved_type="$(sed -n "s/^Le_Keylength='\([^']*\)'$/\1/p" "$_mdk_path.conf")" || return
    _assertText "$_mdk_type" "$_mdk_saved_type" || return
    openssl req -in "$_mdk_csr" -noout -verify -config /dev/null || return
    _mdk_key_pub="$(openssl pkey -in "$_mdk_key" -pubout)" || return
    _mdk_csr_pub="$(openssl req -in "$_mdk_csr" -pubkey -noout -config /dev/null)" || return
    _assertText "$_mdk_key_pub" "$_mdk_csr_pub" || return
    _csr_text_file "$_mdk_csr" "$_mdk_path.txt" || return
    _mdk_csr_type="$(sed -n 's/^ *Public Key Algorithm: //p' "$_mdk_path.txt")"
    _assertText "ML-DSA-$_mdk_bits" "$_mdk_csr_type" || return
    _assertText "$_mdk_type" "$("$lehome/$PROJECT_ENTRY" _readKeyLengthFromCSR "$_mdk_csr")" || return
    if ! _csr_eku_has "$_mdk_path.txt" "TLS Web Server Authentication, TLS Web Client Authentication"; then
      __fail "A default ML-DSA CSR must carry serverAuth,clientAuth like an EC CSR."
      return 1
    fi
  done

  "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --create-csr --domain "$_mdk_domain" --keylength "$_mdk_type" --extended-key-usage serverAuth || return
  _csr_text_file "$_mdk_csr" "$_mdk_path.txt" || return
  if _csr_eku_has "$_mdk_path.txt" "TLS Web Client Authentication"; then
    __fail "The ML-DSA CSR unexpectedly includes clientAuth."
    return 1
  fi
  if ! _csr_eku_has "$_mdk_path.txt" "TLS Web Server Authentication"; then
    __fail "The ML-DSA CSR must preserve an explicitly requested Extended Key Usage."
    return 1
  fi

  _mdk_saved_csr="$(openssl dgst -sha256 <"$_mdk_csr")" || return
  if "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --create-csr --domain "$_mdk_domain" --keylength mldsa-44; then
    __fail "Unexpectedly accepted ML-DSA-44 for an existing ML-DSA-87 domain key."
    return 1
  fi
  _assertText "$_mdk_saved_csr" "$(openssl dgst -sha256 <"$_mdk_csr")" || return

  if "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --create-csr --domain "$_mdk_domain" --ecc; then
    __fail "--ecc selected an ML-DSA key before an EC key existed."
    return 1
  fi
  "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --create-domain-key --domain "$_mdk_domain" --keylength ec-384 || return
  "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --create-csr --domain "$_mdk_domain" --ecc || return
  _mdk_ecc_path="$_mdk_home/${_mdk_domain}_ecc/$_mdk_domain"
  _mdk_ecc_key_pub="$(openssl pkey -in "$_mdk_ecc_path.key" -pubout)" || return
  _mdk_ecc_csr_pub="$(openssl req -in "$_mdk_ecc_path.csr" -pubkey -noout -config /dev/null)" || return
  _assertText "$_mdk_ecc_key_pub" "$_mdk_ecc_csr_pub" || return
  _assertText secp384r1 "$("$lehome/$PROJECT_ENTRY" _readKeyLengthFromCSR "$_mdk_ecc_path.csr")" || return
  _assertText "$_mdk_saved_csr" "$(openssl dgst -sha256 <"$_mdk_csr")" || return

  _mdk_info="$("$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --info --domain "$_mdk_domain" --mldsa)" || return
  _assertText "$_mdk_path.conf" "$(printf '%s\n' "$_mdk_info" | sed -n 's/^DOMAIN_CONF=//p')" || return
  _assertText "$_mdk_type" "$(printf '%s\n' "$_mdk_info" | sed -n 's/^Le_Keylength=//p')" || return
  _mdk_info="$("$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --info --domain "$_mdk_domain" --ecc)" || return
  _assertText "$_mdk_ecc_path.conf" "$(printf '%s\n' "$_mdk_info" | sed -n 's/^DOMAIN_CONF=//p')" || return
  _assertText ec-384 "$(printf '%s\n' "$_mdk_info" | sed -n 's/^Le_Keylength=//p')" || return

  _mdk_bad_domain="mldsa-66.example.invalid"
  if "$lehome/$PROJECT_ENTRY" --home "$_mdk_home" --config-home "$_mdk_home" \
    --create-domain-key --domain "$_mdk_bad_domain" --keylength mldsa-66; then
    __fail "Unexpectedly accepted an unknown ML-DSA domain key type."
    return 1
  fi
  _assertText "" "$(find "$_mdk_home" -name "$_mdk_bad_domain.key" -print)" || return

  #The key algorithm probe must leave the one passphrase line for openssl req.
  _mdk_ec_key="$_mdk_home/ec384.key"
  _mdk_ec_csr="$_mdk_home/ec384.csr"
  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:secp384r1 \
    -aes-128-cbc -pass pass:acme-test -out "$_mdk_ec_key" || return
  (
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    ACME_OPENSSL_BIN=openssl
    #Force the passphrase source in case OpenSSL can open a terminal.
    openssl() {
      case "$1" in
        pkey | req)
          case " $* " in
            *" -passin "*) ;;
            *) set -- "$@" -passin stdin ;;
          esac
          ;;
      esac
      command openssl "$@"
    }
    printf '%s\n' acme-test | _createcsr ec384.example.invalid "" \
      "$_mdk_ec_key" "$_mdk_ec_csr" "$_mdk_home/ec384.csr.conf"
  ) || return
  _csr_text_file "$_mdk_ec_csr" "$_mdk_ec_csr.txt" || return
  if ! _csr_eku_has "$_mdk_ec_csr.txt" "TLS Web Server Authentication, TLS Web Client Authentication"; then
    __fail "The default EC CSR must keep serverAuth and clientAuth."
    return 1
  fi
}

#csr textfile
#Writes the text dump of a CSR to a file. An ML-DSA-87 dump is ~25 KB, and
#ksh93 (illumos /bin/sh) sometimes lost part of it in a $(...) capture.
_csr_text_file() {
  openssl req -in "$1" -noout -text -config /dev/null >"$2"
}

#textfile text
#True if text appears in or after the Extended Key Usage header of a CSR
#text dump.
_csr_eku_has() {
  sed -n '/X509v3 Extended Key Usage:/,$p' "$1" | grep "$2" >/dev/null
}
#_createcsr: empty EKU -> serverAuth,clientAuth for every key type,
#"$NO_VALUE" -> no extendedKeyUsage extension (DigiCert MTC sandbox),
#anything else -> written as given.
le_test_createcsr_eku() {
  lehome="$DEFAULT_HOME"
  _cce_home="$(_kl_tmphome)"
  [ "$_cce_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _cce_types="ec"
  if openssl genpkey -algorithm ML-DSA-44 >/dev/null 2>&1 && "$lehome/$PROJECT_ENTRY" --help | grep 'mldsa-44' >/dev/null; then
    _cce_types="ec mldsa"
  fi
  for _cce_type in $_cce_types; do
    _cce_key="$_cce_home/$_cce_type.key"
    if [ "$_cce_type" = "ec" ]; then
      openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:secp384r1 -out "$_cce_key" || return
    else
      openssl genpkey -algorithm ML-DSA-44 -out "$_cce_key" || return
    fi
    for _cce_case in default none explicit; do
      _cce_csr="$_cce_home/$_cce_type-$_cce_case.csr"
      _cce_eku=""
      if [ "$_cce_case" = "explicit" ]; then
        _cce_eku="clientAuth"
      fi
      (
        set -- :
        . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
        ACME_OPENSSL_BIN=openssl
        if [ "$_cce_case" = "none" ]; then
          _cce_eku="$NO_VALUE"
        fi
        _createcsr eku.example.invalid "" "$_cce_key" "$_cce_csr" "$_cce_home/$_cce_type-$_cce_case.conf" "" "$_cce_eku"
      ) || return
      _csr_text_file "$_cce_csr" "$_cce_csr.txt" || return
      _cce_got="none"
      if grep "TLS Web Server Authentication, TLS Web Client Authentication" "$_cce_csr.txt" >/dev/null; then
        _cce_got="default"
      elif _csr_eku_has "$_cce_csr.txt" "TLS Web Client Authentication"; then
        _cce_got="explicit"
      elif grep "X509v3 Extended Key Usage:" "$_cce_csr.txt" >/dev/null; then
        _cce_got="other"
      fi
      _assertText "$_cce_case" "$_cce_got" || return
    done
  done
}

le_test_mldsa_list_and_renew() {
  lehome="$DEFAULT_HOME"
  _mldsa_unsupported && return 0
  _mlr_home="$(_kl_tmphome)"
  [ "$_mlr_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _mlr_domain="same-cert.example.invalid"
  _kl_fake_domain "$_mlr_home" "$_mlr_domain" "_ecc" ec-384 "" key || return
  _kl_fake_domain "$_mlr_home" "$_mlr_domain" "_mldsa" mldsa-65 "" key || return

  _mlr_list="$("$lehome/$PROJECT_ENTRY" --home "$_mlr_home" --config-home "$_mlr_home" --list --listraw)" || return
  _assertText "$(printf '%s\n' "$_mlr_domain|\"ec-384\"" "$_mlr_domain|\"mldsa-65\"")" \
    "$(printf '%s\n' "$_mlr_list" | grep "^$_mlr_domain|" | cut -d '|' -f 1,2)" || return

  (
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    LE_WORKING_DIR="$_mlr_home"
    LE_CONFIG_HOME="$_mlr_home"
    CERT_HOME="$_mlr_home"
    NO_ARI=1
    FORCE=1
    _send_notify() { return 0; }
    issue() { printf '%s|%s|%s\n' "$2" "$4" "${DOMAIN_PATH##*/}" >>"$_mlr_home/issued.log"; }
    renewAll >/dev/null 2>&1
  ) || return
  _assertText "$(printf '%s\n' "$_mlr_domain|ec-384|${_mlr_domain}_ecc" "$_mlr_domain|mldsa-65|${_mlr_domain}_mldsa")" \
    "$(cat "$_mlr_home/issued.log")" || return

  # Without a key selector the ECC cert wins over the ML-DSA cert, and an
  # ML-DSA cert is used only when the domain has no RSA or ECC cert.
  _mlr_info="$("$lehome/$PROJECT_ENTRY" --home "$_mlr_home" --config-home "$_mlr_home" \
    --info --domain "$_mlr_domain")" || return
  _assertText "$_mlr_home/${_mlr_domain}_ecc/$_mlr_domain.conf" \
    "$(printf '%s\n' "$_mlr_info" | sed -n 's/^DOMAIN_CONF=//p')" || return
  _mlr_only="only-mldsa.example.invalid"
  _kl_fake_domain "$_mlr_home" "$_mlr_only" "_mldsa" mldsa-44 "" key || return
  _mlr_info="$("$lehome/$PROJECT_ENTRY" --home "$_mlr_home" --config-home "$_mlr_home" \
    --info --domain "$_mlr_only")" || return
  _assertText "$_mlr_home/${_mlr_only}_mldsa/$_mlr_only.conf" \
    "$(printf '%s\n' "$_mlr_info" | sed -n 's/^DOMAIN_CONF=//p')" || return
  _assertText mldsa-44 "$(printf '%s\n' "$_mlr_info" | sed -n 's/^Le_Keylength=//p')"
}

#A CA whose directory has no revokeCert (the DigiCert MTC sandbox) must make
#--revoke fail at once, without POSTing to an empty URL.
le_test_revoke_no_endpoint() {
  lehome="$DEFAULT_HOME"
  if ! grep "no revokeCert in" "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, no revokeCert guard in this branch"
    return 0
  fi
  _rne_home="$(_kl_tmphome)"
  [ "$_rne_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _rne_d="revoke.example.invalid"
  _kl_fake_domain "$_rne_home" "$_rne_d" "" 2048 "" cer || return
  printf '%s\n' '-----BEGIN CERTIFICATE-----' 'AAAA' '-----END CERTIFICATE-----' >"$_rne_home/$_rne_d/$_rne_d.cer" || return 1
  #The output goes to a file, not into $(...): ksh93 (illumos /bin/sh)
  #loses the stderr of a subshell captured with 2>&1 in a command substitution.
  (
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    LE_WORKING_DIR="$_rne_home"
    LE_CONFIG_HOME="$_rne_home"
    CERT_HOME="$_rne_home"
    _initAPI() { ACME_REVOKE_CERT=""; }
    _send_signed_request() {
      echo called >>"$_rne_home/posted"
      return 0
    }
    revoke "$_rne_d" "" ""
  ) >"$_rne_home/revoke.out" 2>&1
  _rne_rc="$?"
  _rne_out="$(cat "$_rne_home/revoke.out")"
  if [ "$_rne_rc" = "0" ]; then
    __fail "revoke succeeded without a revokeCert endpoint."
    return 1
  fi
  _rne_msg=""
  case "$_rne_out" in
  *"does not support revocation"*) _rne_msg="yes" ;;
  esac
  _assertText "yes" "$_rne_msg" || return
  _assertText "" "$(cat "$_rne_home/posted" 2>/dev/null)"
}

le_test_digicert_sandbox_mldsa() {
  if [ "$TEST_DIGICERT_SANDBOX" != "1" ]; then
    _info "Skipped, set TEST_DIGICERT_SANDBOX=1 to test DigiCert sandbox issuance"
    return 0
  fi
  if [ -z "$TestingDomain" ]; then
    __fail "DigiCert sandbox issuance needs TestingDomain."
    return 1
  fi
  if ! openssl genpkey -algorithm ML-DSA-44 >/dev/null 2>&1; then
    __fail "DigiCert sandbox issuance needs OpenSSL with ML-DSA support."
    return 1
  fi

  umask 077
  _dsm_home="$(_kl_tmphome)"
  [ "$_dsm_home" ] || { __fail "Cannot create a temp dir for DigiCert sandbox issuance."; return 1; }

  for _dsm_variant in 44 65 87; do
    _dsm_cert="$_dsm_home/mldsa-$_dsm_variant.pem"
    _dsm_key="$_dsm_home/mldsa-$_dsm_variant.key"
    "$DEFAULT_HOME/$PROJECT_ENTRY" --issue --server https://acme.mtc.digicert.dev/directory \
      --home "$_dsm_home" --config-home "$_dsm_home" --cert-home "$_dsm_home/certs-$_dsm_variant" \
      --standalone --httpport "${TEST_DIGICERT_HTTP_PORT:-80}" --domain "$TestingDomain" \
      --accountkeylength ec-384 --keylength "mldsa-$_dsm_variant" \
      --cert-file "$_dsm_cert" --key-file "$_dsm_key" || return

    _dsm_host="$(openssl x509 -in "$_dsm_cert" -noout -checkhost "$TestingDomain")" || return
    _assertText "Hostname $TestingDomain does match certificate" "$_dsm_host" || return
    _dsm_cert_pub="$(openssl x509 -in "$_dsm_cert" -pubkey -noout)" || return
    _dsm_key_pub="$(openssl pkey -in "$_dsm_key" -pubout)" || return
    _assertText "$_dsm_key_pub" "$_dsm_cert_pub" || return
    if ! printf '%s\n' "$_dsm_cert_pub" | openssl asn1parse -inform PEM | grep ":ML-DSA-$_dsm_variant\$" >/dev/null; then
      __fail "Expected an ML-DSA-$_dsm_variant certificate from DigiCert sandbox."
      return 1
    fi
    _dsm_conf="$_dsm_home/certs-$_dsm_variant/${TestingDomain}_mldsa/$TestingDomain.conf"
    _dsm_saved_type="$(sed -n "s/^Le_Keylength='\([^']*\)'$/\1/p" "$_dsm_conf")" || return
    _assertText "mldsa-$_dsm_variant" "$_dsm_saved_type" || return
    _info "Verified DigiCert sandbox certificate for ML-DSA-$_dsm_variant"
  done
}

#Let's Encrypt staging issues Merkle Tree Certificates with the mtcshortlived
#profile, for ML-DSA-44 keys only. The CA sends the leaf alone, so the full
#chain is that cert and the CA file is empty; both must still install, and
#the cert must still export to PKCS#12.
le_test_letsencrypt_mtc() {
  if [ "$TEST_LE_MTC" != "1" ]; then
    _info "Skipped, set TEST_LE_MTC=1 to test Let's Encrypt staging MTC issuance"
    return 0
  fi
  if [ -z "$TestingDomain" ]; then
    __fail "Let's Encrypt MTC issuance needs TestingDomain."
    return 1
  fi
  if ! openssl genpkey -algorithm ML-DSA-44 >/dev/null 2>&1; then
    __fail "Let's Encrypt MTC issuance needs OpenSSL with ML-DSA support."
    return 1
  fi

  umask 077
  _lem_home="$(_kl_tmphome)"
  [ "$_lem_home" ] || { __fail "Cannot create a temp dir for Let's Encrypt MTC issuance."; return 1; }
  _lem_conf="$_lem_home/certs/${TestingDomain}_mldsa/$TestingDomain.conf"
  _lem_cert="$_lem_home/cert.pem"
  _lem_key="$_lem_home/key.pem"
  _lem_full="$_lem_home/fullchain.pem"
  _lem_ca="$_lem_home/ca.pem"
  _lem_serial=""

  for _lem_step in issue renew; do
    if [ "$_lem_step" = "issue" ]; then
      #the port the tunnel serves: Le_HTTPPort or 80
      "$DEFAULT_HOME/$PROJECT_ENTRY" --issue --server letsencrypt_test \
        --home "$_lem_home" --config-home "$_lem_home" --cert-home "$_lem_home/certs" \
        --standalone --httpport "${Le_HTTPPort:-80}" --domain "$TestingDomain" \
        --keylength mldsa-44 --cert-profile mtcshortlived \
        --cert-file "$_lem_cert" --key-file "$_lem_key" \
        --fullchain-file "$_lem_full" --ca-file "$_lem_ca" >"$_lem_home/issue.out" 2>&1
      _lem_rc="$?"
      cat "$_lem_home/issue.out"
      _assertText "0" "$_lem_rc" || return
      #there is no CA cert, so acme.sh must not point at one
      if grep "The intermediate CA cert is in" "$_lem_home/issue.out" >/dev/null; then
        __fail "acme.sh reported an intermediate CA cert for the MTC leaf."
        return 1
      fi
    else
      #a renewal sends the ARI "replaces" field; while the CA rejects it for
      #an MTC, acme.sh orders again without it. It installs every file again,
      #so stale copies must be replaced.
      printf "%s\n" stale >"$_lem_ca"
      printf "%s\n" stale >"$_lem_key"
      "$DEFAULT_HOME/$PROJECT_ENTRY" --renew --force \
        --home "$_lem_home" --config-home "$_lem_home" --cert-home "$_lem_home/certs" \
        --domain "$TestingDomain" || return
    fi

    _lem_host="$(openssl x509 -in "$_lem_cert" -noout -checkhost "$TestingDomain")" || return
    _assertText "Hostname $TestingDomain does match certificate" "$_lem_host" || return
    _lem_cert_pub="$(openssl x509 -in "$_lem_cert" -pubkey -noout)" || return
    _lem_key_pub="$(openssl pkey -in "$_lem_key" -pubout)" || return
    _assertText "$_lem_key_pub" "$_lem_cert_pub" || return
    if ! printf '%s\n' "$_lem_cert_pub" | openssl asn1parse -inform PEM | grep ":ML-DSA-44\$" >/dev/null; then
      __fail "Expected an ML-DSA-44 certificate from Let's Encrypt staging ($_lem_step)."
      return 1
    fi
    _assertText "mtcshortlived" "$(sed -n "s/^Le_Certificate_Profile='\([^']*\)'$/\1/p" "$_lem_conf")" || return
    _assertText "mldsa-44" "$(sed -n "s/^Le_Keylength='\([^']*\)'$/\1/p" "$_lem_conf")" || return

    #the leaf only: the installed full chain is the cert, the CA file is empty
    _assertText "1" "$(grep -c "^$BEGIN_CERT" "$_lem_cert")" || return
    if ! _pf_same_bytes "$_lem_cert" "$_lem_full"; then
      __fail "The installed full chain is not the MTC leaf alone ($_lem_step)."
      return 1
    fi
    _assertText "empty" "$(test -f "$_lem_ca" && test ! -s "$_lem_ca" && echo empty)" || return

    _lem_new_serial="$(openssl x509 -in "$_lem_cert" -noout -serial)" || return
    if [ "$_lem_new_serial" = "$_lem_serial" ]; then
      __fail "The renewal did not install a new certificate."
      return 1
    fi
    _lem_serial="$_lem_new_serial"
    _info "Verified Let's Encrypt MTC certificate: $_lem_step"
  done

  #no CA cert to add: the PFX holds the cert alone
  "$DEFAULT_HOME/$PROJECT_ENTRY" --to-pkcs12 --password test \
    --home "$_lem_home" --config-home "$_lem_home" --cert-home "$_lem_home/certs" \
    --domain "$TestingDomain" >/dev/null || return
  _lem_p12="$(openssl pkcs12 -in "$_lem_home/certs/${TestingDomain}_mldsa/$TestingDomain.pfx" -nokeys -passin pass:test 2>/dev/null)" || { __fail "Cannot read the MTC PFX."; return 1; }
  _assertText "1" "$(printf "%s\n" "$_lem_p12" | grep -c "^$BEGIN_CERT")" || return
  _assertText "$_lem_serial" "$(printf "%s\n" "$_lem_p12" | openssl x509 -noout -serial)" || return
  _lem_p12key="$(openssl pkcs12 -in "$_lem_home/certs/${TestingDomain}_mldsa/$TestingDomain.pfx" -nocerts -nodes -passin pass:test 2>/dev/null)" || { __fail "Cannot read the key of the MTC PFX."; return 1; }
  _lem_p12pub="$(printf "%s\n" "$_lem_p12key" | openssl pkey -pubout 2>/dev/null)" || { __fail "Cannot read the public key of the MTC PFX key."; return 1; }
  [ "$_lem_key_pub" ] || { __fail "No public key of the MTC key."; return 1; }
  _assertText "$_lem_key_pub" "$_lem_p12pub" || return
  _info "Verified Let's Encrypt MTC certificate: pkcs12"
}

le_test_mldsa_account_key_errors() {
  lehome="$DEFAULT_HOME"
  _mldsa_unsupported && return 0
  _make_home="$(_kl_tmphome)"
  [ "$_make_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _make_ca="https://ca.invalid/directory"

  if _make_error="$("$lehome/$PROJECT_ENTRY" --create-account-key --accountkeylength mldsa-66 \
    --home "$_make_home" --config-home "$_make_home" --server "$_make_ca" 2>&1)"; then
    __fail "Unexpectedly accepted an unknown ML-DSA parameter set."
    return 1
  fi
  case "$_make_error" in
    *--accountkeylength*mldsa-66*) ;;
    *) __fail "Missing account key type error: $_make_error"; return 1 ;;
  esac
  _assertText '' "$(find "$_make_home" -name 'account.key' -print)" || return

  printf '%s\n' '#!/usr/bin/env sh' 'exit 1' >"$_make_home/openssl" || return 1
  chmod 700 "$_make_home/openssl" || return 1
  if _make_error="$(CA_HOME="" CA_CONF="" ACCOUNT_CONF_PATH="" ACCOUNT_KEY_PATH="" \
    "$lehome/$PROJECT_ENTRY" --create-account-key --accountkeylength mldsa-44 \
    --home "$_make_home" --config-home "$_make_home" --server "$_make_ca" \
    --openssl-bin "$_make_home/openssl" 2>&1)"; then
    __fail "Unexpectedly created an ML-DSA key without OpenSSL support."
    return 1
  fi
  case "$_make_error" in
    *ML-DSA-44*OpenSSL*) ;;
    *) __fail "Missing ML-DSA capability error: $_make_error"; return 1 ;;
  esac
  _assertText '' "$(find "$_make_home" -name 'account.key' -print)"
}

#ec-256 and the P-256 curve names openssl takes are no longer recommended
#and map to ec-384, every other key length maps to nothing
_sh_keylength_replacement() {
  if ! grep "_keylength_replacement" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1 ; then
    _info "Skipped, no ec-256 deprecation in this branch"
    return 0
  fi
  lehome="$DEFAULT_HOME"

  for _klp_len in ec-256 prime256v1 secp256r1 P-256; do
    _assertText "ec-384" "$($lehome/$PROJECT_ENTRY _keylength_replacement "$_klp_len")"  ||  return
  done
  for _klp_len in ec-384 ec-521 secp384r1 2048 ec-256-extra ""; do
    _assertText "" "$($lehome/$PROJECT_ENTRY _keylength_replacement "$_klp_len")"  ||  return
  done
}

#Prints a new temp dir, nothing if none can be made. A case that gets
#nothing must stop: an empty --home would be the CI home. The dir is made
#under the TMPHOME_ROOT of the case, which _run removes after the case.
_kl_tmphome() {
  if [ "$TMPHOME_ROOT" ] && [ -d "$TMPHOME_ROOT" ]; then
    _klt_dir="$(mktemp -d "$TMPHOME_ROOT/home.XXXXXX" 2>/dev/null)"
  else
    _klt_dir="$(mktemp -d 2>/dev/null)"
  fi
  if [ "$_klt_dir" ] && [ -d "$_klt_dir" ]; then
    printf '%s\n' "$_klt_dir"
  fi
}

#home domain isecc
#Runs renew with --force and no network: the CA directory and the account
#are stubbed and the new order fails, the way a CA outage does. Prints the
#return code of renew.
_kl_renew_offline() {
  (
    _klo_home="$1"
    _klo_domain="$2"
    _klo_ecc="$3"
    #sourcing runs main "$@": give it a no-op
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    LE_WORKING_DIR="$_klo_home"
    LE_CONFIG_HOME="$_klo_home"
    CERT_HOME="$_klo_home"
    NO_ARI=1
    FORCE=1
    _initAPI() {
      ACME_NEW_ORDER="https://ca.invalid/new-order"
      return 0
    }
    _regAccount() {
      return 0
    }
    _on_before_issue() {
      return 0
    }
    _send_notify() {
      return 0
    }
    _send_signed_request() {
      code=503
      response='{"type":"urn:ietf:params:acme:error:serverInternal","status":503,"detail":"down"}'
      return 1
    }
    renew "$_klo_domain" "$_klo_ecc" >/dev/null 2>&1
    echo "$?"
  )
}

#home domain dir-suffix keylength keep file
#Writes the conf of an issued domain and a placeholder key or csr file.
_kl_fake_domain() {
  _klf_dir="$1/$2$3"
  mkdir -p "$_klf_dir"
  printf "Le_Domain='%s'\nLe_Alt='no'\nLe_Webroot='no'\nLe_API='https://ca.invalid/directory'\n" "$2" >"$_klf_dir/$2.conf"
  if [ "$4" ]; then
    printf "Le_Keylength='%s'\n" "$4" >>"$_klf_dir/$2.conf"
  fi
  if [ "$5" ]; then
    printf "Le_KeepKeylength='%s'\n" "$5" >>"$_klf_dir/$2.conf"
  fi
  echo "placeholder" >"$_klf_dir/$2.$6"
}

#The commands that create a key refuse ec-256 (and the P-256 curve names) for
#--keylength and --accountkeylength unless --force is given, before anything
#is created or sent to a CA, and name the option in the error. A command
#_process does not check (a renewal, --cron) that registers a new account is
#refused when the account key is made. The other commands ignore the key
#length, so ec-256 must not make them fail. A temp home keeps the CI account
#and certs untouched.
le_test_keylength_refused() {
  if ! grep "_keylength_replacement" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1 ; then
    _info "Skipped, no ec-256 deprecation in this branch"
    return 0
  fi
  lehome="$DEFAULT_HOME"
  _klr_home="$(_kl_tmphome)"
  [ "$_klr_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _klr_d="keylength.example.com"
  _klr_key="$_klr_home/$_klr_d$ECC_SUFFIX/$_klr_d.key"

  _klr_got=""
  for _klr_args in "--create-domain-key -d $_klr_d -k ec-256" "--create-domain-key -d $_klr_d -k prime256v1" "--issue -d $_klr_d --standalone -k P-256"; do
    _klr_out="$($lehome/$PROJECT_ENTRY --home "$_klr_home" --config-home "$_klr_home" $_klr_args 2>&1)"
    _klr_rc="$?"
    _klr_verdict=notrefused
    case "$_klr_out" in
    *"--keylength "*" is no longer recommended"*) _klr_verdict=refused ;;
    esac
    if [ "$_klr_rc" = "0" ]; then
      _klr_verdict="${_klr_verdict}0"
    fi
    _klr_got="$_klr_got $_klr_verdict"
  done
  _assertText " refused refused refused" "$_klr_got"  ||  return

  _klr_got=""
  for _klr_args in "--create-account-key -ak ec-256" "--create-account-key -ak secp256r1" "--issue -d $_klr_d --standalone -ak ec-256" "--sign-csr --csr $_klr_home/none.csr -w $_klr_home -ak ec-256" "--register-account -ak ec-256" "--update-account-key -ak ec-256"; do
    _klr_out="$($lehome/$PROJECT_ENTRY --home "$_klr_home" --config-home "$_klr_home" $_klr_args 2>&1)"
    _klr_rc="$?"
    _klr_verdict=notrefused
    case "$_klr_out" in
    *"--accountkeylength "*" is no longer recommended"*) _klr_verdict=refused ;;
    esac
    if [ "$_klr_rc" = "0" ]; then
      _klr_verdict="${_klr_verdict}0"
    fi
    _klr_got="$_klr_got $_klr_verdict"
  done
  _assertText " refused refused refused refused refused refused" "$_klr_got"  ||  return

  #the account key a renewal would make when it registers a new account
  _klr_out="$(LE_WORKING_DIR="$_klr_home" LE_CONFIG_HOME="$_klr_home" $lehome/$PROJECT_ENTRY _create_account_key ec-256 2>&1)"
  _klr_rc="$?"
  _klr_verdict=notrefused
  case "$_klr_out" in
  *"--accountkeylength ec-256 is no longer recommended"*) _klr_verdict=refused ;;
  esac
  if [ "$_klr_rc" = "0" ]; then
    _klr_verdict="${_klr_verdict}0"
  fi
  _assertText "refused" "$_klr_verdict"  ||  return

  _assertcmd "$lehome/$PROJECT_ENTRY --home '$_klr_home' --config-home '$_klr_home' --list -k ec-256 -ak ec-256"  ||  return
  _assertnotexists "$_klr_key"  ||  return

  if [ -z "$NO_ECC_CASES" ]; then
    _assertcmd "$lehome/$PROJECT_ENTRY --home '$_klr_home' --config-home '$_klr_home' --create-domain-key -d $_klr_d -k ec-256 --force"  ||  return
    _assertexists "$_klr_key"  ||  return
    _klr_out="$($lehome/$PROJECT_ENTRY --home "$_klr_home" --config-home "$_klr_home" --create-account-key -ak ec-256 --force 2>&1)"
    _klr_rc="$?"
    _klr_verdict=notcreated
    case "$_klr_out" in
    *"Account key creation OK"*) _klr_verdict=created ;;
    esac
    _assertText "created 0" "$_klr_verdict $_klr_rc"  ||  return
  fi

  rm -rf "$_klr_home"
}

#Which key length a renewal asks issue() for: ec-256 moves to ec-384 unless
#the domain conf pins it (an inherited variable does not) or the cert is
#signed from the user's own CSR; the P-256 curve names count as ec-256;
#--force is no opt-out; an empty Le_Keylength is 2048. Runs renewAll with a
#stub issue(), nothing is sent anywhere.
le_test_keylength_renew_policy() {
  if ! grep "_keylength_replacement" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1 ; then
    _info "Skipped, no ec-256 deprecation in this branch"
    return 0
  fi
  lehome="$DEFAULT_HOME"
  _krp_home="$(_kl_tmphome)"
  [ "$_krp_home" ] || { __fail "Cannot create a temp dir."; return 1; }

  _kl_fake_domain "$_krp_home" a.example.com "$ECC_SUFFIX" ec-256 1 key
  _kl_fake_domain "$_krp_home" b.example.com "$ECC_SUFFIX" ec-256 "" key
  _kl_fake_domain "$_krp_home" c.example.com "$ECC_SUFFIX" ec-256 "" csr
  _kl_fake_domain "$_krp_home" d.example.com "$ECC_SUFFIX" prime256v1 "" csr
  _kl_fake_domain "$_krp_home" e.example.com "$ECC_SUFFIX" P-256 "" key
  _kl_fake_domain "$_krp_home" f.example.com "" "" "" key
  (
    _krp_h="$_krp_home"
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    LE_WORKING_DIR="$_krp_h"
    LE_CONFIG_HOME="$_krp_h"
    CERT_HOME="$_krp_h"
    NO_ARI=1
    FORCE=1
    Le_KeepKeylength=1
    export Le_KeepKeylength
    _send_notify() {
      return 0
    }
    issue() {
      echo "$2:$4" >>"$_krp_h/issued.log"
      return 0
    }
    renewAll >/dev/null 2>&1
  )
  _krp_want="$(printf "%s\n" "a.example.com:ec-256" "b.example.com:ec-384" "c.example.com:ec-256" "d.example.com:prime256v1" "e.example.com:ec-384" "f.example.com:2048")"
  _assertText "$_krp_want" "$(cat "$_krp_home/issued.log" 2>/dev/null)"  ||  return

  rm -rf "$_krp_home"
}

#A renewal that moves ec-256 to ec-384 makes the new key as <key>.new and
#keeps the domain key and Le_Keylength until the new cert is there, so a
#renewal that fails at the CA leaves the key that matches the cert.
le_test_keylength_renew_staged() {
  if [ "$NO_ECC_CASES" ] || [ "$NO_ECC_384" ] ; then
    _info "Skipped by NO_ECC_CASES or NO_ECC_384"
    return 0
  fi
  if ! grep "_keylength_replacement" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1 ; then
    _info "Skipped, no ec-256 deprecation in this branch"
    return 0
  fi
  lehome="$DEFAULT_HOME"
  _krs_home="$(_kl_tmphome)"
  [ "$_krs_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _krs_d="staged.example.com"
  _krs_dir="$_krs_home/$_krs_d$ECC_SUFFIX"
  _krs_key="$_krs_dir/$_krs_d.key"
  _krs_conf="$_krs_dir/$_krs_d.conf"

  _assertcmd "$lehome/$PROJECT_ENTRY --home '$_krs_home' --config-home '$_krs_home' --create-domain-key -d $_krs_d -k ec-256 --force"  ||  return
  printf "Le_Domain='%s'\nLe_Alt='no'\nLe_Webroot='no'\nLe_API='https://ca.invalid/directory'\n" "$_krs_d" >>"$_krs_conf"
  cat "$_krs_key" >"$_krs_home/key.saved"

  _assertText "1" "$(_kl_renew_offline "$_krs_home" "$_krs_d" "ecc")"  ||  return
  _assertText "same" "$(_kl_same "$_krs_home/key.saved" "$_krs_key")"  ||  return
  _assertText "ec-256" "$(DOMAIN_CONF="$_krs_conf" $lehome/$PROJECT_ENTRY _readdomainconf Le_Keylength)"  ||  return
  _assertexists "$_krs_key.new"  ||  return
  _krs_curve=other
  case "$(openssl ec -in "$_krs_key.new" -noout -text 2>/dev/null)" in
  *secp384r1*) _krs_curve=secp384r1 ;;
  esac
  _assertText "secp384r1" "$_krs_curve"  ||  return
  #the CSR sent to the CA is for the staged key
  _assertText "secp384r1" "$($lehome/$PROJECT_ENTRY _readKeyLengthFromCSR "$_krs_dir/$_krs_d.csr")"  ||  return
  #the ec-256 key is backed up before the order
  _assertText "same" "$(_kl_same "$_krs_home/key.saved" "$_krs_dir/backup/key.ec-256.bak")"  ||  return

  rm -rf "$_krs_home"
}

#--always-force-new-domain-key: a renewal that moves ec-256 to ec-384 uses
#the pre-generated ec-256 key (it may be published in TLSA) and pre-generates
#an ec-384 one, the next renewal uses that. Older versions did not save
#Le_NextKeylength, their next key has the domain key length.
le_test_keylength_next_key_local() {
  if [ "$NO_ECC_CASES" ] || [ "$NO_ECC_384" ] ; then
    _info "Skipped by NO_ECC_CASES or NO_ECC_384"
    return 0
  fi
  if ! grep "_keylength_replacement" "acme.sh/$PROJECT_ENTRY" >/dev/null 2>&1 ; then
    _info "Skipped, no ec-256 deprecation in this branch"
    return 0
  fi
  lehome="$DEFAULT_HOME"
  _knl_home="$(_kl_tmphome)"
  [ "$_knl_home" ] || { __fail "Cannot create a temp dir."; return 1; }
  _knl_d="nextkey.example.com"
  _knl_dir="$_knl_home/$_knl_d$ECC_SUFFIX"
  _knl_key="$_knl_dir/$_knl_d.key"
  _knl_conf="$_knl_dir/$_knl_d.conf"

  _assertcmd "$lehome/$PROJECT_ENTRY --home '$_knl_home' --config-home '$_knl_home' --create-domain-key -d $_knl_d -k ec-256 --force"  ||  return
  $lehome/$PROJECT_ENTRY _createkey ec-256 "$_knl_key.next" >/dev/null 2>&1
  _assertexists "$_knl_key.next"  ||  return
  printf "Le_Domain='%s'\nLe_Alt='no'\nLe_Webroot='no'\nLe_API='https://ca.invalid/directory'\nLe_ForceNewDomainKey='1'\n" "$_knl_d" >>"$_knl_conf"

  #the CA is down: the renewal signs its CSR with the pre-generated key, but
  #the domain key, the next key and the saved lengths stay, also on retry.
  #What a renewal that gets its cert does is in _sh_issue_next_key.
  cat "$_knl_key" >"$_knl_home/key.saved"
  cat "$_knl_key.next" >"$_knl_home/next.saved"
  _knl_lens="$(DOMAIN_CONF="$_knl_conf" $lehome/$PROJECT_ENTRY _readdomainconf Le_Keylength),$(DOMAIN_CONF="$_knl_conf" $lehome/$PROJECT_ENTRY _readdomainconf Le_NextKeylength)"
  _knl_next_pub="$(openssl pkey -in "$_knl_key.next" -pubout 2>/dev/null)"
  [ "$_knl_next_pub" ] || { __fail "Cannot read the public key of $_knl_key.next"; return 1; }
  for _knl_try in 1 2; do
    #each renewal must make its own CSR
    if [ -f "$_knl_dir/$_knl_d.csr" ]; then
      mv "$_knl_dir/$_knl_d.csr" "$_knl_home/csr.$_knl_try"
    fi
    _assertText "1" "$(_kl_renew_offline "$_knl_home" "$_knl_d" "ecc")"  ||  return
    _assertText "same" "$(_kl_same "$_knl_home/key.saved" "$_knl_key")"  ||  return
    _assertText "same" "$(_kl_same "$_knl_home/next.saved" "$_knl_key.next")"  ||  return
    _assertText "$_knl_lens" "$(DOMAIN_CONF="$_knl_conf" $lehome/$PROJECT_ENTRY _readdomainconf Le_Keylength),$(DOMAIN_CONF="$_knl_conf" $lehome/$PROJECT_ENTRY _readdomainconf Le_NextKeylength)"  ||  return
    _assertText "$_knl_next_pub" "$(openssl req -in "$_knl_dir/$_knl_d.csr" -pubkey -noout -config /dev/null 2>/dev/null)"  ||  return
    _assertnotexists "$_knl_key.new"  ||  return
    #an ec-256 key replaced by an ec-256 key is not backed up
    _assertnotexists "$_knl_dir/backup/key.ec-256.bak"  ||  return
  done

  rm -rf "$_knl_home"
}

#--to-pkcs12 / --to-pkcs8 must fail when openssl fails: the export helpers
#ended with an if whose status (0) replaced openssl's, so a failed export
#printed Success and exited 0, even with an older export file left in place
le_test_pkcs_export_status() {
  lehome="$DEFAULT_HOME"
  _pks_dir="$(mktemp -d)"
  _pks_d="pkcs.example.com"
  _pks_p="$_pks_dir/$_pks_d"
  _pks_cmd="$lehome/$PROJECT_ENTRY --home $_pks_dir --config-home $_pks_dir -d $_pks_d"
  _pks_pfx_line="Le_PFXPassword='__ACME_BASE64__START_dGVzdA==__ACME_BASE64__END_'"
  _pks_p8_line="Le_PKCS8Password='__ACME_BASE64__START_dGVzdDg=__ACME_BASE64__END_'"
  mkdir -p "$_pks_p"

  #no key and no cert: both exports fail, say so, and save no password
  _pks_out="$($_pks_cmd --to-pkcs12 --password test 2>&1)"
  _assertText "1" "$?"  ||  return
  _pks_out="$_pks_out
$($_pks_cmd --to-pkcs8 --password test8 2>&1)"
  _assertText "1" "$?"  ||  return
  _pks_msgs=""
  case "$_pks_out" in
  *"Cannot export the PFX file: $_pks_p/$_pks_d.pfx"*) _pks_msgs="${_pks_msgs}pfx" ;;
  esac
  case "$_pks_out" in
  *"Cannot export the PKCS8 file: $_pks_p/$_pks_d.pkcs8"*) _pks_msgs="${_pks_msgs},pkcs8" ;;
  esac
  case "$_pks_out" in
  *Success*) _pks_msgs="${_pks_msgs},success" ;;
  esac
  _assertText "pfx,pkcs8" "$_pks_msgs"  ||  return
  _assertText "" "$(grep "Password=" "$_pks_p/$_pks_d.conf" 2>/dev/null)"  ||  return

  #a self-signed cert serves as cert and ca; same minimal config as
  #__gen_csr_and_read_altnames, since NetBSD openssl has no default one
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$_pks_dir/req.conf"
  openssl genrsa 2048 >"$_pks_p/$_pks_d.key" 2>/dev/null
  openssl req -new -x509 -sha256 -days 1 -key "$_pks_p/$_pks_d.key" -subj "/CN=$_pks_d" -config "$_pks_dir/req.conf" -out "$_pks_p/$_pks_d.cer" >/dev/null 2>&1
  cp "$_pks_p/$_pks_d.cer" "$_pks_p/ca.cer"

  #both exports succeed and save their passwords
  $_pks_cmd --to-pkcs12 --password test >/dev/null 2>&1
  _assertText "0" "$?"  ||  return
  _assertText "1" "$(test -f "$_pks_p/$_pks_d.pfx" && echo 1)"  ||  return
  $_pks_cmd --to-pkcs8 --password test8 >/dev/null 2>&1
  _assertText "0" "$?"  ||  return
  _assertText "1" "$(test -f "$_pks_p/$_pks_d.pkcs8" && echo 1)"  ||  return
  _assertText "$_pks_pfx_line" "$(grep "^Le_PFXPassword=" "$_pks_p/$_pks_d.conf")"  ||  return
  _assertText "$_pks_p8_line" "$(grep "^Le_PKCS8Password=" "$_pks_p/$_pks_d.conf")"  ||  return

  #the key is gone: the re-exports fail although the files of the first
  #export are still there, and the saved passwords stay those of those files
  mv "$_pks_p/$_pks_d.key" "$_pks_p/$_pks_d.key.gone"
  $_pks_cmd --to-pkcs12 --password other >/dev/null 2>&1
  _assertText "1" "$?"  ||  return
  $_pks_cmd --to-pkcs8 --password other >/dev/null 2>&1
  _assertText "1" "$?"  ||  return
  _assertText "$_pks_pfx_line" "$(grep "^Le_PFXPassword=" "$_pks_p/$_pks_d.conf")"  ||  return
  _assertText "$_pks_p8_line" "$(grep "^Le_PKCS8Password=" "$_pks_p/$_pks_d.conf")"  ||  return

  for _pks_f in "$_pks_d.key.gone" "$_pks_d.cer" ca.cer "$_pks_d.pfx" "$_pks_d.pkcs8" "$_pks_d.conf"; do
    rm -f "$_pks_p/$_pks_f"
  done
  rm -f "$_pks_dir/req.conf"
  #account.conf appears when the environment holds a setting acme.sh saves,
  #e.g. ACME_USE_WGET=1 in the wget CI jobs
  rm -f "$_pks_dir/account.conf"
  rmdir "$_pks_p" "$_pks_dir"
}

#_json_encode and _json_decode must pass backslashes through untouched:
#they used to pipe the string through echo, and dash's echo interprets
#backslash escapes, so the \\. MarkdownV2 escapes the telegram notify hook
#builds collapsed to \. in the JSON body and Telegram rejected the message
#(issue 7212). bash's echo does not, which is why only dash-based systems
#(Debian, docker images with /bin/sh = dash) were affected.
_sh_json_encode() {
  #a double backslash survives encoding; the trailing newline becomes \n
  _assertText 'acme\\.sh works\\.\n' "$(printf '%s\n' 'acme\\.sh works\\.' | "$lehome/$PROJECT_ENTRY" _json_encode)"  ||  return

  #double quotes are escaped and an embedded newline is encoded
  _assertText 'say \"hi\"\nbye\n' "$(printf 'say "hi"\nbye\n' | "$lehome/$PROJECT_ENTRY" _json_encode)"  ||  return

  #decode unescapes \/ only; the \n and \\ JSON escapes stay as they are
  _assertText '{"url":"https://ca/dir","detail":"line\nbreak \\ end"}' "$(printf '%s\n' '{"url":"https:\/\/ca\/dir","detail":"line\nbreak \\ end"}' | "$lehome/$PROJECT_ENTRY" _json_decode)"  ||  return
}

#home
_cdn_clean() {
  rm -f "$1/ca.test/acme/dir/account.key" "$1/ca.test/acme/dir/account.json" "$1/ca.test/acme/dir/ca.conf"
  rm -f "$1/ca.test/acme/dir?action=renew&orderId=1/account.key" "$1/ca.test/acme/dir?action=renew&orderId=1/account.json" "$1/ca.test/acme/dir?action=renew&orderId=1/ca.conf"
  rmdir "$1/ca.test/acme/dir?action=renew&orderId=1" "$1/ca.test/acme/dir" "$1/ca.test/acme" "$1/ca.test" "$1" 2>/dev/null
  return 0
}

#home
_cdn_steps() {
  _cdn_url='https://ca.test/acme/dir?action=renew&orderId=1'
  _cdn_new="$1/ca.test/acme/dir"
  _cdn_old="$1/ca.test/acme/dir?action=renew&orderId=1"

  #an account in the dir named with the query string moves to the dir
  #without it, with its account.json and ca.conf
  mkdir -p "$_cdn_old"
  printf "%s\n" "querykey" >"$_cdn_old/account.key"
  printf "%s\n" "{}" >"$_cdn_old/account.json"
  printf "%s\n" "ACCOUNT_URL='https://ca.test/acct/1'" >"$_cdn_old/ca.conf"
  CA_HOME="$1" ACME_DIRECTORY="$_cdn_url" "$lehome/$PROJECT_ENTRY" _initpath >/dev/null 2>&1
  _assertText "querykey" "$(cat "$_cdn_new/account.key" 2>/dev/null)"  ||  return
  _assertText "{}" "$(cat "$_cdn_new/account.json" 2>/dev/null)"  ||  return
  _assertText "ACCOUNT_URL='https://ca.test/acct/1'" "$(cat "$_cdn_new/ca.conf" 2>/dev/null)"  ||  return
  _cdn_left=no
  if [ -f "$_cdn_old/account.key" ]; then
    _cdn_left=yes
  fi
  _assertText "no" "$_cdn_left"  ||  return

  #an account already in the dir without the query string is kept, and the
  #one in the query dir is left alone
  printf "%s\n" "querykey2" >"$_cdn_old/account.key"
  CA_HOME="$1" ACME_DIRECTORY="$_cdn_url" "$lehome/$PROJECT_ENTRY" _initpath >/dev/null 2>&1
  _assertText "querykey" "$(cat "$_cdn_new/account.key" 2>/dev/null)"  ||  return
  _assertText "querykey2" "$(cat "$_cdn_old/account.key" 2>/dev/null)"  ||  return
}

#issue 7368: the CA dir, where the account and ca.conf live, comes from the
#directory URL. A query string is not part of it: DigiCert takes
#"?action=renew&orderId=N" on its directory URL to act on one existing order,
#with the same account, which must not need another registration.
_sh_ca_dir_name() {
  _assertText "one.digicert.com/mpki/api/v1/acme/v2/directory" "$("$lehome/$PROJECT_ENTRY" _ca_dir_name 'https://one.digicert.com/mpki/api/v1/acme/v2/directory?action=renew&orderId=555123456')"  ||  return
  _assertText "one.digicert.com/mpki/api/v1/acme/v2/directory" "$("$lehome/$PROJECT_ENTRY" _ca_dir_name 'https://one.digicert.com/mpki/api/v1/acme/v2/directory')"  ||  return
  _assertText "acme-v02.api.letsencrypt.org/directory" "$("$lehome/$PROJECT_ENTRY" _ca_dir_name 'https://acme-v02.api.letsencrypt.org/directory')"  ||  return
  #the port is left out, as it always was
  _assertText "localhost/dir" "$("$lehome/$PROJECT_ENTRY" _ca_dir_name 'https://localhost:14000/dir')"  ||  return
  #keepquery gives the dir as it was before the query string was left out
  _assertText "ca.test/acme/dir?action=renew&orderId=1" "$("$lehome/$PROJECT_ENTRY" _ca_dir_name 'https://ca.test/acme/dir?action=renew&orderId=1' keepquery)"  ||  return

  _cdn_home="$(pwd)/ca_dir_name"
  _cdn_clean "$_cdn_home"
  _cdn_steps "$_cdn_home"
  _cdn_ret="$?"
  _cdn_clean "$_cdn_home"
  return "$_cdn_ret"
}

#_wget2_headers turns what wget2 -S writes to stderr into what curl
#--dump-header writes: the header blocks only, without wget2's own framing
#lines, whose "HTTP response 201 Created [url]" callers would take for the
#status line. For a response without a body wget2 prints no block, so only a
#status line is rebuilt from that line. Every input ends with a newline:
#Solaris sed drops an unterminated last line.
_sh_wget2_headers() {
  #a 201 with a body
  _w2t_out="$(printf "[0] Downloading 'https://ca.test/new-order' ...\n# got header 87 bytes:\nHTTP/1.1 201 Created\r\nReplay-Nonce: nonce-1\r\nLocation: https://ca.test/order/1\r\n\r\nHTTP response 201 Created [https://ca.test/new-order]\n" | $lehome/$PROJECT_ENTRY _wget2_headers | tr -d '\r')"
  _assertText "$(printf 'HTTP/1.1 201 Created\nReplay-Nonce: nonce-1\nLocation: https://ca.test/order/1')" "$_w2t_out"  ||  return
  #a 301 without a body, then the 200 it leads to
  _w2t_out="$(printf "[0] Downloading 'https://ca.test/a' ...\nHTTP response 301 Moved Permanently [https://ca.test/a]\nEnqueue https://ca.test/b\n[0] Downloading 'https://ca.test/b' ...\n# got header 60 bytes:\nHTTP/1.1 200 OK\r\nReplay-Nonce: nonce-2\r\n\r\nHTTP response 200 OK [https://ca.test/b]\n" | $lehome/$PROJECT_ENTRY _wget2_headers | tr -d '\r')"
  _assertText "$(printf 'HTTP/1.1 200 OK\nReplay-Nonce: nonce-2')" "$_w2t_out"  ||  return
  #an error with a body, as --content-on-error keeps it
  _w2t_out="$(printf "[0] Downloading 'https://ca.test/new-order' ...\n# got header 70 bytes:\nHTTP/1.1 400 Bad Request\r\nContent-Type: application/problem+json\r\n\r\nHTTP ERROR response 400 Bad Request [https://ca.test/new-order]\n" | $lehome/$PROJECT_ENTRY _wget2_headers | tr -d '\r')"
  _assertText "$(printf 'HTTP/1.1 400 Bad Request\nContent-Type: application/problem+json')" "$_w2t_out"  ||  return
  #no body: the empty 200 of a revocation, and an error without a body
  _assertText "HTTP/1.1 200" "$(printf "[0] Downloading 'https://ca.test/revoke-cert' ...\nHTTP response 200 OK [https://ca.test/revoke-cert]\n" | $lehome/$PROJECT_ENTRY _wget2_headers)"  ||  return
  _assertText "HTTP/1.1 404" "$(printf "[0] Downloading 'https://ca.test/x' ...\nHTTP ERROR response 404 Not Found [https://ca.test/x]\n" | $lehome/$PROJECT_ENTRY _wget2_headers)"  ||  return
  #what --save-headers wrote for a HEAD comes through unchanged
  _assertText "$(printf 'HTTP/1.1 200 OK\nReplay-Nonce: nonce-3')" "$(printf "HTTP/1.1 200 OK\r\nReplay-Nonce: nonce-3\r\n" | $lehome/$PROJECT_ENTRY _wget2_headers | tr -d '\r')"  ||  return
  #nothing in, nothing out
  _assertText "" "$(printf "" | $lehome/$PROJECT_ENTRY _wget2_headers)"  ||  return
}

#Retry-After on a processing or ready order: HARICA answers with an HTTP-date
#(discussion 7190), Pebble too, and it must never reach a numeric test
#("integer expression expected"). Delay-seconds print as is, a date turns into
#the seconds left until then, a date in the past or anything unparseable
#prints nothing so the caller falls back to its own delay. The headers come
#from curl with CRLF line ends.
_sh_retryafter_seconds() {
  _ras_hdr="$(printf 'HTTP/2 200\r\nretry-after: 5\r\ncontent-length: 0\r\n')"
  _assertText "5" "$(printf "%s\n" "$_ras_hdr" | $lehome/$PROJECT_ENTRY _retryafter_seconds)"  ||  return
  _ras_hdr="$(printf 'HTTP/1.1 200 OK\r\nRetry-After: 120 \r\n')"
  _assertText "120" "$(printf "%s\n" "$_ras_hdr" | $lehome/$PROJECT_ENTRY _retryafter_seconds)"  ||  return

  #a date in the future: the delay is measured against the clock, so allow
  #the seconds the two _time calls may straddle
  _ras_hdr="$(printf 'HTTP/2 200\r\nretry-after: Fri, 01 Jan 2038 00:00:00 GMT\r\n')"
  _ras_expect="$((2145916800 - $($lehome/$PROJECT_ENTRY _time)))"
  _ras_got="$(printf "%s\n" "$_ras_hdr" | $lehome/$PROJECT_ENTRY _retryafter_seconds)"
  _ras_verdict="out of range: $_ras_got vs $_ras_expect"
  if [ "$_ras_got" ] && [ "$_ras_got" -le "$_ras_expect" ] && [ "$_ras_got" -ge "$((_ras_expect - 10))" ]; then
    _ras_verdict="in range"
  fi
  _assertText "in range" "$_ras_verdict"  ||  return

  #a date in the past, an unparseable value, no header at all
  _ras_hdr="$(printf 'HTTP/2 200\r\nretry-after: Sun, 06 Nov 1994 08:49:37 GMT\r\n')"
  _assertText "" "$(printf "%s\n" "$_ras_hdr" | $lehome/$PROJECT_ENTRY _retryafter_seconds)"  ||  return
  _ras_hdr="$(printf 'HTTP/2 200\r\nretry-after: soon\r\n')"
  _assertText "" "$(printf "%s\n" "$_ras_hdr" | $lehome/$PROJECT_ENTRY _retryafter_seconds)"  ||  return
  _ras_hdr="$(printf 'HTTP/2 200\r\ncontent-length: 0\r\n')"
  _assertText "" "$(printf "%s\n" "$_ras_hdr" | $lehome/$PROJECT_ENTRY _retryafter_seconds)"  ||  return
}

#_httpdate2time converts the IMF-fixdate form of an HTTP-date in shell
#arithmetic, so the result must not depend on the platform's date(1) or on
#the locale. The reference values come from GNU date -u -d ... +%s.
_sh_httpdate2time() {
  #the RFC 9110 example, the epoch, the HARICA header from discussion 7190
  _assertText "784111777" "$($lehome/$PROJECT_ENTRY _httpdate2time "Sun, 06 Nov 1994 08:49:37 GMT")"  ||  return
  _assertText "0" "$($lehome/$PROJECT_ENTRY _httpdate2time "Thu, 01 Jan 1970 00:00:00 GMT")"  ||  return
  _assertText "1786624574" "$($lehome/$PROJECT_ENTRY _httpdate2time "Thu, 13 Aug 2026 12:36:14 GMT")"  ||  return
  #the leap day and the day after it, the year-end, the last second before 2^31
  _assertText "1835481599" "$($lehome/$PROJECT_ENTRY _httpdate2time "Tue, 29 Feb 2028 23:59:59 GMT")"  ||  return
  _assertText "1835481600" "$($lehome/$PROJECT_ENTRY _httpdate2time "Wed, 01 Mar 2028 00:00:00 GMT")"  ||  return
  _assertText "2019686399" "$($lehome/$PROJECT_ENTRY _httpdate2time "Sat, 31 Dec 2033 23:59:59 GMT")"  ||  return
  _assertText "2145916800" "$($lehome/$PROJECT_ENTRY _httpdate2time "Fri, 01 Jan 2038 00:00:00 GMT")"  ||  return
  #case does not matter for the names
  _assertText "784111777" "$($lehome/$PROJECT_ENTRY _httpdate2time "sun, 06 nov 1994 08:49:37 GMT")"  ||  return

  #what the old poll loop produced, delay-seconds, a zone other than GMT,
  #a month that does not exist, a year before the epoch: all print nothing
  for _hdt_bad in "Thu,13Aug202612" "120" "Sun, 06 Nov 1994 08:49:37 EST" "Sun, 06 Xyz 1994 08:49:37 GMT" "Sun, 06 Nov 1969 08:49:37 GMT" ""; do
    _hdt_verdict=parsed
    if ! _hdt_out="$($lehome/$PROJECT_ENTRY _httpdate2time "$_hdt_bad" 2>/dev/null)"; then
      _hdt_verdict=rejected
    fi
    _assertText "rejected []" "$_hdt_verdict [$_hdt_out]"  ||  return
  done
}

#_ssldate2time reads the notAfter date that openssl prints. BusyBox and OmniOS
#have no date(1) call for the plain text; before the fix the renewal time was
#not capped by the cert expiry there and a negative --days failed (issue 7547).
#The reference values come from GNU date -u -d ... +%s.
_sh_ssldate2time() {
  if ! sed -n '/^_ssldate2time()/,/^}/p' "$lehome/$PROJECT_ENTRY" | grep '_httpdate2time' >/dev/null; then
    _info "Skipped, _ssldate2time has no fix for issue 7547 in this branch"
    return 0
  fi
  #openssl pads a one-digit day with a space; issue() checks the status too
  _assertText "1798792142
status=0" "$($lehome/$PROJECT_ENTRY _ssldate2time "Jan  1 08:29:02 2027 GMT"; echo "status=$?")"  ||  return
  _assertText "2019686399" "$($lehome/$PROJECT_ENTRY _ssldate2time "Dec 31 23:59:59 2033 GMT")"  ||  return
  _assertText "1835481599" "$($lehome/$PROJECT_ENTRY _ssldate2time "Feb 29 23:59:59 2028 GMT")"  ||  return
  #a native Windows OpenSSL under Cygwin ends the line with a CR
  _assertText "1798792142" "$($lehome/$PROJECT_ENTRY _ssldate2time "$(printf 'Jan  1 08:29:02 2027 GMT\r')")"  ||  return

  #anything else fails and prints nothing
  _sdt_verdict=parsed
  if ! _sdt_out="$($lehome/$PROJECT_ENTRY _ssldate2time "garbage" 2>/dev/null)"; then
    _sdt_verdict=rejected
  fi
  _assertText "rejected []" "$_sdt_verdict [$_sdt_out]"  ||  return
}

#_send_signed_request retries a gateway error instead of handing the caller
#a body it cannot parse. ZeroSSL served 502 and 504 from acme.zerossl.com
#for days in 2026-08, on newNonce, on the authz poll and on finalize, and
#every issue died on the first one: the body is the proxy's html, the authz
#poll finds no "status" in it and gives up with "Unknown status". A 500 is
#the ACME implementation itself answering and must still reach the caller.
_sh_gateway_error_codes() {
  for _gec in 502 503 504; do
    _gec_verdict=notretried
    if $lehome/$PROJECT_ENTRY _is_gateway_error "$_gec" >/dev/null 2>&1; then
      _gec_verdict=retried
    fi
    _assertText "retried $_gec" "$_gec_verdict $_gec"  ||  return
  done

  for _gec in 200 201 400 403 404 409 429 500 501; do
    _gec_verdict=notretried
    if $lehome/$PROJECT_ENTRY _is_gateway_error "$_gec" >/dev/null 2>&1; then
      _gec_verdict=retried
    fi
    _assertText "notretried $_gec" "$_gec_verdict $_gec"  ||  return
  done

  #no status at all: curl never got an answer, which is a different failure
  #and must not be mistaken for a gateway telling us to come back
  _gec_verdict=notretried
  if $lehome/$PROJECT_ENTRY _is_gateway_error "" >/dev/null 2>&1; then
    _gec_verdict=retried
  fi
  _assertText "notretried empty" "$_gec_verdict empty"  ||  return
}

#The waits _send_signed_request uses when the CA sends no Retry-After. They
#have to grow: a flat two seconds spent the whole twenty attempt budget in
#forty eight seconds, shorter than the gateway outages that motivated it,
#so a renewal starting inside one could never wait it out.
_sh_retry_backoff() {
  _assertText "2" "$($lehome/$PROJECT_ENTRY _retry_backoff_sec 1)"   ||  return
  _assertText "5" "$($lehome/$PROJECT_ENTRY _retry_backoff_sec 2)"   ||  return
  _assertText "10" "$($lehome/$PROJECT_ENTRY _retry_backoff_sec 3)"  ||  return
  _assertText "20" "$($lehome/$PROJECT_ENTRY _retry_backoff_sec 4)"  ||  return
  #the cap holds for the rest of the budget, and for anything unexpected
  _assertText "20" "$($lehome/$PROJECT_ENTRY _retry_backoff_sec 20)" ||  return
  _assertText "20" "$($lehome/$PROJECT_ENTRY _retry_backoff_sec 0)"  ||  return

  #never zero and never empty: either would turn the retry loop into a busy
  #spin against a CA that is already struggling
  _rb_verdict=ok
  for _rb_n in 1 2 3 4 5 20 99; do
    _rb_v="$($lehome/$PROJECT_ENTRY _retry_backoff_sec "$_rb_n")"
    if [ -z "$_rb_v" ] || [ "$_rb_v" -lt 1 ]; then
      _rb_verdict="attempt $_rb_n gave '$_rb_v'"
    fi
  done
  _assertText "ok" "$_rb_verdict"  ||  return
}

#scenario: runs _send_signed_request against a stub _post and prints
#"rc|code|posts". The nonce HEAD always answers; the signed POST follows the
#scenario. _post runs inside $(...) there, so the stub counts its POSTs in a
#file. A failed POST leaves the nonce answer in $HTTP_HEADER, so a status read
#after a failure would be a stale 200.
_sst_run() {
  _sst_log="$(pwd)/signed_request.posts"
  : >"$_sst_log"
  (
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _sst_scenario="$1"
    HTTP_HEADER="$(pwd)/signed_request.header"
    ACME_NEW_NONCE="https://acme.invalid/new-nonce"
    ACCOUNT_URL="https://acme.invalid/acct/1"
    _CACHED_NONCE=""
    code=""
    _calcjwk() {
      return 0
    }
    _sign() {
      echo "c2ln"
    }
    _sleep() {
      return 0
    }
    _post() {
      if [ "$4" = "HEAD" ]; then
        printf 'HTTP/1.1 200 OK\r\nReplay-Nonce: nonce\r\n\r\n' >"$HTTP_HEADER"
        return 0
      fi
      echo post >>"$_sst_log"
      _sst_n="$(wc -l <"$_sst_log" | tr -d ' ')"
      case "$_sst_scenario" in
      down)
        return 35
        ;;
      blip)
        if [ "$_sst_n" = "1" ]; then
          return 28
        fi
        printf 'HTTP/1.1 200 OK\r\nReplay-Nonce: nonce2\r\n\r\n' >"$HTTP_HEADER"
        printf '%s' '{"status":"valid"}'
        ;;
      caerror)
        printf 'HTTP/1.1 400 Bad Request\r\nReplay-Nonce: nonce2\r\n\r\n' >"$HTTP_HEADER"
        printf '%s' '{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"bad"}'
        ;;
      esac
      return 0
    }
    _send_signed_request "https://acme.invalid/finalize/1" "{}" >/dev/null 2>&1
    _sst_rc="$?"
    printf '%s|%s|%s' "$_sst_rc" "$code" "$(wc -l <"$_sst_log" | tr -d ' ')"
  )
  rm -f "$_sst_log" "$(pwd)/signed_request.header"
}

#A signed POST that gets no answer at all (curl 7, 28, 35) is retried like a
#gateway error. The status of _post used to be tested only after a nonce
#reset had overwritten it, so the failure went on as a success, the status
#read from whatever $HTTP_HEADER still held, and the caller blamed the CA:
#"Finalize code was not 200" on a finalize that never reached it (#7320).
le_test_signed_request_transport_error() {
  lehome="$DEFAULT_HOME"

  #the whole retry budget is spent, then the request fails
  _assertText "1||20" "$(_sst_run down)"  ||  return
  #one dropped connection costs one retry, not the order
  _assertText "0|200|2" "$(_sst_run blip)"  ||  return
  #an error the CA did answer is the caller's to read, and is sent once
  _assertText "0|400|1" "$(_sst_run caerror)"  ||  return
}

#Which revokeCert answers mean the certificate is revoked. Retrying through
#a gateway error can land on a request the CA already carried out, and it
#then answers alreadyRevoked: the reply to the first attempt was eaten, not
#the revocation. ZeroSSL did exactly that on 2026-08-30, and reporting it as
#a failure sent acme.sh on to retry with the domain key for a certificate
#that was already gone.
_sh_revoked_response() {
  #the plain success: revokeCert answers 200 with an empty body
  _rr_verdict=notrevoked
  if $lehome/$PROJECT_ENTRY _is_revoked_response "" >/dev/null 2>&1; then
    _rr_verdict=revoked
  fi
  _assertText "revoked empty" "$_rr_verdict empty"  ||  return

  _rr_already='{"type":"urn:ietf:params:acme:error:alreadyRevoked","status":400,"detail":"The certificate is already revoked"}'
  _rr_verdict=notrevoked
  if $lehome/$PROJECT_ENTRY _is_revoked_response "$_rr_already" >/dev/null 2>&1; then
    _rr_verdict=revoked
  fi
  _assertText "revoked already" "$_rr_verdict already"  ||  return

  #any other error is still an error: it must not be swallowed
  _rr_other='{"type":"urn:ietf:params:acme:error:unauthorized","status":403,"detail":"No authorization provided for name example.com"}'
  _rr_verdict=notrevoked
  if $lehome/$PROJECT_ENTRY _is_revoked_response "$_rr_other" >/dev/null 2>&1; then
    _rr_verdict=revoked
  fi
  _assertText "notrevoked other" "$_rr_verdict other"  ||  return

  _rr_verdict=notrevoked
  if $lehome/$PROJECT_ENTRY _is_revoked_response "some unexpected body" >/dev/null 2>&1; then
    _rr_verdict=revoked
  fi
  _assertText "notrevoked body" "$_rr_verdict body"  ||  return

  #the bare word is not the error type: a body that only mentions it must not
  #be read as a revocation, because claiming one that never happened is far
  #worse than reporting a failure for one that did
  _rr_word='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"reason must not be alreadyRevoked here"}'
  _rr_verdict=notrevoked
  if $lehome/$PROJECT_ENTRY _is_revoked_response "$_rr_word" >/dev/null 2>&1; then
    _rr_verdict=revoked
  fi
  _assertText "notrevoked word" "$_rr_verdict word"  ||  return
}

#code body: prints yes if _is_deactivated_response accepts the answer
_idr_verdict() {
  if $lehome/$PROJECT_ENTRY _is_deactivated_response "$1" "$2" >/dev/null 2>&1; then
    echo yes
  else
    echo no
  fi
}

#Which answers to {"status":"deactivated"} posted to an authorization mean it
#is deactivated: a 2xx code and the status member, whether the CA prints its
#JSON on one line (ZeroSSL) or spread over lines (Boulder).
#_send_signed_request returns 0 on an HTTP error too, so an error answer must
#not count, and neither may a body that only mentions the word.
_sh_is_deactivated_response() {
  _idr_one='{"identifier":{"type":"dns","value":"example.com"},"status":"deactivated","expires":"2027-01-01T01:37:34Z","challenges":[]}'
  _assertText "yes one-line" "$(_idr_verdict 200 "$_idr_one") one-line"  ||  return

  _idr_lines="$(printf '%s\n' '{' '  "identifier": {' '    "type": "dns",' '    "value": "example.com"' '  },' '  "status": "deactivated",' '  "challenges": []' '}')"
  _assertText "yes lines" "$(_idr_verdict 200 "$_idr_lines") lines"  ||  return

  _idr_pending='{"identifier":{"type":"dns","value":"example.com"},"status":"pending","challenges":[{"type":"http-01","status":"pending"}]}'
  _assertText "no pending" "$(_idr_verdict 200 "$_idr_pending") pending"  ||  return

  #step-ca: it takes no payload on the authorization url
  _idr_stepca='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"expected POST-as-GET"}'
  _assertText "no stepca" "$(_idr_verdict 400 "$_idr_stepca") stepca"  ||  return

  #the body alone does not decide it: an error code is an error
  _assertText "no code" "$(_idr_verdict 403 "$_idr_one") code"  ||  return

  _idr_word='{"type":"urn:ietf:params:acme:error:unauthorized","status":403,"detail":"cannot be deactivated","requestedStatus":"deactivated"}'
  _assertText "no word" "$(_idr_verdict 200 "$_idr_word") word"  ||  return

  _assertText "no empty" "$(_idr_verdict 200 "") empty"  ||  return

  _assertText "no 300" "$(_idr_verdict 300 "$_idr_one") 300"  ||  return
}

#scenario: runs _deactivate example.com against a stub _send_signed_request
#and prints "rc|requests|posted". The stub answers the new order, then the
#authorization read, then the deactivation POST, the way the scenario says,
#and answers any request it did not expect with an error; posted is the
#number of {"status":"deactivated"} POSTs to the authorization url.
_dza_run() {
  (
    _dza_scenario="$1"
    #sourcing runs main "$@": give it a no-op, not the scenario name
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _dza_n=0
    _dza_posted=0
    Le_API=""
    ACME_NEW_ORDER="https://ca.invalid/new-order"
    _dza_valid=""
    if [ "$_dza_scenario" = "valid_ok" ] || [ "$_dza_scenario" = "valid_refused" ] || [ "$_dza_scenario" = "valid_transport" ] || [ "$_dza_scenario" = "two_valid" ]; then
      _dza_valid="1"
    fi
    _initpath() {
      DOMAIN_CONF="/dev/null"
    }
    _send_signed_request() {
      _dza_n=$((_dza_n + 1))
      code=599
      response='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"unexpected request"}'
      if [ "$_dza_n" = "1" ]; then
        if [ "$1" != "https://ca.invalid/new-order" ] || [ "$2" != '{"identifiers": [{"type":"dns","value":"example.com"}]}' ]; then
          return 0
        fi
        code=201
        response='{"status":"pending","authorizations":["https://ca.invalid/authz/1"]}'
        if [ "$_dza_scenario" = "unsafeurl" ]; then
          response='{"status":"pending","authorizations":["--version"]}'
        fi
        return 0
      fi
      if [ "$_dza_n" = "2" ]; then
        if [ "$1" != "https://ca.invalid/authz/1" ] || [ "$2" ]; then
          return 0
        fi
        code=200
        response='{"identifier":{"type":"dns","value":"example.com"},"status":"pending","challenges":[{"type":"http-01","url":"https://ca.invalid/chall/1","status":"pending","token":"t"}]}'
        if [ "$_dza_valid" ]; then
          response='{"identifier":{"type":"dns","value":"example.com"},"status":"valid","challenges":[{"type":"http-01","url":"https://ca.invalid/chall/1","status":"valid","token":"t"}]}'
        fi
        if [ "$_dza_scenario" = "two_valid" ]; then
          response='{"identifier":{"type":"dns","value":"example.com"},"status":"valid","challenges":[{"type":"http-01","url":"https://ca.invalid/chall/1","status":"valid","token":"t"},{"type":"dns-01","url":"https://ca.invalid/chall/2","status":"valid","token":"t"}]}'
        fi
        if [ "$_dza_scenario" = "readerror" ]; then
          code=503
          response='{"type":"urn:ietf:params:acme:error:serverInternal","status":503,"detail":"down"}'
        fi
        return 0
      fi
      if [ "$1" != "https://ca.invalid/authz/1" ] || [ "$2" != '{"status":"deactivated"}' ]; then
        return 0
      fi
      _dza_posted=$((_dza_posted + 1))
      if [ "$_dza_scenario" = "pending_transport" ] || [ "$_dza_scenario" = "valid_transport" ]; then
        return 1
      fi
      if [ "$_dza_scenario" = "pending_refused" ] || [ "$_dza_scenario" = "valid_refused" ]; then
        code=400
        response='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"expected POST-as-GET"}'
        return 0
      fi
      #a second POST to the same authorization: it is deactivated already
      if [ "$_dza_posted" -gt 1 ]; then
        code=400
        response='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"already deactivated"}'
        return 0
      fi
      code=200
      response='{"identifier":{"type":"dns","value":"example.com"},"status":"deactivated","challenges":[]}'
      return 0
    }
    _deactivate example.com >/dev/null 2>&1
    echo "$?|$_dza_n|$_dza_posted"
  )
}

#--deactivate on a new order. A pending authorization (the CA did not reuse a
#valid one) is deactivated as it is: it used to "trigger validation" on an
#empty url for 6 minutes, report success and stay pending, and ZeroSSL then
#answered the next order's polls on it with "Retry-After: 86400". A refusal,
#a lost request, a failed authorization read or an authorization url that is
#not http(s) is a failure, never "Successfully deactivated!".
le_test_deactivate_authz() {
  lehome="$DEFAULT_HOME"

  _assertText "0|3|1" "$(_dza_run pending_ok)"  ||  return
  _assertText "1|3|1" "$(_dza_run pending_refused)"  ||  return
  _assertText "1|3|1" "$(_dza_run pending_transport)"  ||  return
  _assertText "0|3|1" "$(_dza_run valid_ok)"  ||  return
  _assertText "1|3|1" "$(_dza_run valid_refused)"  ||  return
  _assertText "1|3|1" "$(_dza_run valid_transport)"  ||  return
  #the POST deactivates the authorization, not a challenge: send it once
  _assertText "0|3|1" "$(_dza_run two_valid)"  ||  return
  #an error answer to the read is not a pending authorization: no POST
  _assertText "1|2|0" "$(_dza_run readerror)"  ||  return
  #the url goes to curl/wget as an argument: never one that is an option
  _assertText "1|1|0" "$(_dza_run unsafeurl)"  ||  return
}

#vlist entries, "domain keyauthorization uri" each: prints the urls that
#_on_issue_err posts to
_oie_run() {
  (
    _oie_vlist=""
    for _oie_e in "$@"; do
      _oie_vlist="$_oie_vlist$(echo "$_oie_e" | tr ' ' '#')#http-01#no#https://ca.invalid/authz/1,"
    done
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    sep='#'
    dvsep=','
    _send_signed_request() {
      echo "post:$1"
    }
    _on_issue_err "" "$_oie_vlist" 2>/dev/null | grep "^post:" | tr '\n' ' '
  )
}

#A failed issue flushes the pending authorizations, and must leave a verified
#domain alone: its challenge url is empty, and each empty url was retried 20
#times, for 6 minutes (#7538), or it is left over from the domain before it.
_sh_on_issue_err_verified() {
  if ! grep 'no pending authz to flush' "$lehome/$PROJECT_ENTRY" >/dev/null; then
    _info "Skipped, this acme.sh does not skip the verified domains"
    return 0
  fi
  _oie_new="new.example.com token.thumb https://ca.invalid/chall/1"
  _oie_new2="new2.example.com token2.thumb https://ca.invalid/chall/2"

  _assertText "post:https://ca.invalid/chall/1 post:https://ca.invalid/chall/2 " "$(_oie_run "a.example.com verified_ok " "$_oie_new" "$_oie_new2")"  ||  return
  _assertText "post:https://ca.invalid/chall/1 " "$(_oie_run "$_oie_new" "a.example.com verified_ok https://ca.invalid/chall/1")"  ||  return
  _assertText "" "$(_oie_run "a.example.com verified_ok ")"  ||  return
}

#Which finalize answers mean "wait", not "give up". Every authorization is
#valid by the time acme.sh finalizes, so an order that is not ready is the
#CA's state lagging behind its own authorizations. ZeroSSL answered
#orderNotReady on 2026-08-31 forty seconds after the authorization went
#valid, and the order was abandoned with all of its challenges passed.
_sh_order_not_ready() {
  _onr_lag='{"type":"urn:ietf:params:acme:error:orderNotReady","status":403,"detail":"The request attempted to finalize an order that is not ready to be finalized"}'
  _onr_verdict=ready
  if $lehome/$PROJECT_ENTRY _is_order_not_ready "$_onr_lag" >/dev/null 2>&1; then
    _onr_verdict=notready
  fi
  _assertText "notready lag" "$_onr_verdict lag"  ||  return

  #a real refusal has to stay a refusal rather than become minutes of waiting
  _onr_bad='{"type":"urn:ietf:params:acme:error:badCSR","status":400,"detail":"CSR contains a key of unsupported size"}'
  _onr_verdict=ready
  if $lehome/$PROJECT_ENTRY _is_order_not_ready "$_onr_bad" >/dev/null 2>&1; then
    _onr_verdict=notready
  fi
  _assertText "ready badcsr" "$_onr_verdict badcsr"  ||  return

  _onr_verdict=ready
  if $lehome/$PROJECT_ENTRY _is_order_not_ready "" >/dev/null 2>&1; then
    _onr_verdict=notready
  fi
  _assertText "ready empty" "$_onr_verdict empty"  ||  return

  #same rule as the revoke check: the bare word is not the error type
  _onr_word='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"orderNotReady is not a valid reason"}'
  _onr_verdict=ready
  if $lehome/$PROJECT_ENTRY _is_order_not_ready "$_onr_word" >/dev/null 2>&1; then
    _onr_verdict=notready
  fi
  _assertText "ready word" "$_onr_verdict word"  ||  return
}

#_post_file sends the body from a file, for what a shell variable cannot
#carry: the binary PKCS#12 that deploy/hp_ews.sh and deploy/zyxel_gs1900.sh
#upload as a multipart form. A local one-shot socat responder saves what
#arrives, so the bytes are compared, not only the status. The custom _H1 and
#the content type must both reach the server under wget as well: wget takes
#an empty --header as "drop every header given so far", which is why
#_post_file never passes one and always sends a content type.
_pf_serve() {
  #port outfile: one connection, answered by the responder in $_pf_responder
  socat -T 30 TCP4-LISTEN:$1,reuseaddr,bind=127.0.0.1 SYSTEM:"sh $_pf_responder $2" >/dev/null 2>&1 &
  _pf_pid="$!"
}

#port needbase64 contenttype: retries until the listener answers, the same
#host property _lb_fetch waits out. Prints "rc|response|status".
_pf_post() {
  _pfp_n=0
  while [ "$_pfp_n" -lt 30 ]; do
    _pfp_n=$((_pfp_n + 1))
    _pfp_resp="$(_post_file "$_pf_body" "http://127.0.0.1:$1/" "$2" "" "$3" 2>/dev/null)"
    _pfp_rc="$?"
    if [ "$_pfp_rc" = "0" ] && [ "$_pfp_resp" ]; then
      break
    fi
    sleep 1
  done
  _pfp_status="$(grep "^HTTP" "$HTTP_HEADER" | _tail_n 1 | cut -d " " -f 2 | tr -d "\r\n")"
  printf '%s|%s|%s' "$_pfp_rc" "$_pfp_resp" "$_pfp_status"
}

#file1 file2: true when both hold the same bytes. Compared through _base64,
#since openssl is already required: cmp comes with diffutils, which the
#minimal fedora, arch and alma images lack. An empty encoding of file1 means
#openssl failed, and must not count as the same.
_pf_same_bytes() {
  _pfsb_a="$(_base64 <"$1")"
  [ -n "$_pfsb_a" ] && [ -f "$2" ] && [ "$_pfsb_a" = "$(_base64 <"$2")" ]
}

le_test_post_file() {
  lehome="$DEFAULT_HOME"

  if ! command -v socat >/dev/null 2>&1; then
    _info "Skipped: socat is not installed"
    return 0
  fi

  _pf_dir="$(pwd)"
  _pf_body="$_pf_dir/post_file.body"
  _pf_responder="$_pf_dir/post_file.responder.sh"

  #NUL, CR, LF, the @ that --data would read as a file name, a quote, a
  #percent, a backslash, a control byte and a high byte: twelve bytes that a
  #variable, printf %s and a text pipeline would each mangle differently
  printf 'a\000b\r\n@"%%\\\001\377z' >"$_pf_body"
  _assertText "12" "$(wc -c <"$_pf_body" | tr -d ' ')"  ||  return

  #reads one request: the headers go to $1.hdr, Content-Length bytes of body
  #go to $1, and the answer is a 201 with the body "ok"
  cat >"$_pf_responder" <<'PFEOF'
_out="$1"
_len=0
: >"$_out.hdr"
while IFS= read -r _line; do
  _line="$(printf '%s' "$_line" | tr -d '\r')"
  if [ -z "$_line" ]; then
    break
  fi
  printf '%s\n' "$_line" >>"$_out.hdr"
  case "$_line" in
  [Cc]ontent-[Ll]ength:*) _len="$(printf '%s' "$_line" | cut -d : -f 2 | tr -d ' ')" ;;
  esac
done
if [ "$_len" -gt 0 ]; then
  dd bs=1 count="$_len" of="$_out" 2>/dev/null
else
  : >"$_out"
fi
printf 'HTTP/1.0 201 Created\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok'
PFEOF

  _pf_port=18090
  for _pf_tool in curl wget; do
    if ! command -v "$_pf_tool" >/dev/null 2>&1; then
      _info "Skipped $_pf_tool: not installed"
      continue
    fi
    _pf_recv="$_pf_dir/post_file.$_pf_tool.recv"
    _pf_out="$_pf_dir/post_file.$_pf_tool.out"
    rm -f "$_pf_recv" "$_pf_recv.hdr" "$_pf_recv.b64" "$_pf_recv.b64.hdr" "$_pf_out" "$_pf_out.b64"
    #a subshell, so that the sourced acme.sh functions do not replace ours
    (
      . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
      if [ "$_pf_tool" = "wget" ]; then
        export ACME_USE_WGET=1
      fi
      export _H1="X-Acme-Test: post-file"
      #the multipart upload the deploy hooks do
      _pf_serve "$_pf_port" "$_pf_recv"
      _pf_post "$_pf_port" "" "multipart/form-data; boundary=acmetest" >"$_pf_out"
      kill "$_pf_pid" 2>/dev/null
      #no content type given and a base64 answer: the default type is what
      #the tool would have sent by itself, and the body still arrives intact
      _pf_serve "$((_pf_port + 1))" "$_pf_recv.b64"
      _pf_post "$((_pf_port + 1))" "base64" "" >"$_pf_out.b64"
      kill "$_pf_pid" 2>/dev/null
    )
    _assertText "0|ok|201" "$(cat "$_pf_out")"  ||  return
    _pf_same=different
    if _pf_same_bytes "$_pf_body" "$_pf_recv"; then
      _pf_same=same
    fi
    _assertText "same $_pf_tool" "$_pf_same $_pf_tool"  ||  return
    _assertText "1" "$(grep -c '^Content-Type: multipart/form-data; boundary=acmetest$' "$_pf_recv.hdr")"  ||  return
    _assertText "1" "$(grep -c '^X-Acme-Test: post-file$' "$_pf_recv.hdr")"  ||  return

    _assertText "0|b2s=|201" "$(cat "$_pf_out.b64")"  ||  return
    _pf_same=different
    if _pf_same_bytes "$_pf_body" "$_pf_recv.b64"; then
      _pf_same=same
    fi
    _assertText "same $_pf_tool base64" "$_pf_same $_pf_tool base64"  ||  return
    _assertText "1" "$(grep -c '^Content-Type: application/x-www-form-urlencoded$' "$_pf_recv.b64.hdr")"  ||  return
    rm -f "$_pf_recv" "$_pf_recv.hdr" "$_pf_recv.b64" "$_pf_recv.b64.hdr" "$_pf_out" "$_pf_out.b64"
    _pf_port=$((_pf_port + 2))
  done

  #a missing body file is an error before any request goes out
  _pf_rc="$( (
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _post_file "$_pf_dir/post_file.missing" "http://127.0.0.1:1/" >/dev/null 2>&1
    echo "$?"
  ) )"
  _assertText "1" "$_pf_rc"  ||  return
  rm -f "$_pf_body" "$_pf_responder"
}

#HEAD is how _send_signed_request fetches a nonce: the Replay-Nonce must reach
#$HTTP_HEADER under curl (-I), wget 1.x (--spider -S) and wget2, which prints
#no headers for a HEAD response, not even with -S, and saves them through
#--save-headers instead. The one-shot socat of le_test_post_file answers with
#a nonce named after the tool, so a header file left by the previous tool can
#not pass for the next one.
le_test_head_nonce() {
  lehome="$DEFAULT_HOME"

  if ! command -v socat >/dev/null 2>&1; then
    _info "Skipped: socat is not installed"
    return 0
  fi

  _pf_responder="$(pwd)/head_nonce.responder.sh"
  cat >"$_pf_responder" <<'HNEOF'
while IFS= read -r _line; do
  _line="$(printf '%s' "$_line" | tr -d '\r')"
  if [ -z "$_line" ]; then
    break
  fi
done
printf 'HTTP/1.1 200 OK\r\nReplay-Nonce: %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n' "$1"
HNEOF

  _hn_port=18190
  for _hn_tool in curl wget; do
    if ! command -v "$_hn_tool" >/dev/null 2>&1; then
      _info "Skipped $_hn_tool: not installed"
      continue
    fi
    #a subshell, so that the sourced acme.sh functions do not replace ours
    _hn_nonce="$( (
      . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
      if [ "$_hn_tool" = "wget" ]; then
        export ACME_USE_WGET=1
      fi
      _pf_serve "$_hn_port" "nonce-$_hn_tool"
      _inithttp
      _hn_n=0
      _hn_got=""
      while [ "$_hn_n" -lt 30 ] && [ -z "$_hn_got" ]; do
        _hn_n=$((_hn_n + 1))
        #a request that never got through must not leave old headers behind
        : >"$HTTP_HEADER"
        _post "" "http://127.0.0.1:$_hn_port/" "" "HEAD" "application/jose+json" >/dev/null 2>&1
        _hn_got="$(grep -i "Replay-Nonce:" "$HTTP_HEADER" | _head_n 1 | tr -d "\r\n " | cut -d ':' -f 2)"
        if [ -z "$_hn_got" ]; then
          sleep 1
        fi
      done
      kill "$_pf_pid" 2>/dev/null
      printf '%s' "$_hn_got"
    ) )"
    _assertText "nonce-$_hn_tool" "$_hn_nonce"  ||  return
    _hn_port=$((_hn_port + 1))
  done
  rm -f "$_pf_responder"
}

#file: the last HTTP status in it
_ge_status() {
  grep "^HTTP" "$1" | _tail_n 1 | cut -d " " -f 2 | tr -d "\r\n"
}

#tool url onlyheader: prints "exit code|HTTP status" of one _get
_ge_get() {
  _ge_tool="$1"
  _ge_url="$2"
  _ge_onlyheader="$3"
  #acme.sh runs its arguments as a command when it is sourced
  set --
  #a subshell, so that the sourced acme.sh functions do not replace ours
  (
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    ACME_USE_WGET=1
    if [ "$_ge_tool" = "curl" ]; then
      ACME_USE_WGET=0
    fi
    #a proxy would answer in place of the refused connection
    export no_proxy=127.0.0.1
    HTTP_HEADER="$_ge_header"
    _inithttp
    if [ "$_ge_tool" = "busybox" ]; then
      _ACME_WGET="sh $_ge_busybox"
      _ACME_WGET2=""
    fi
    : >"$HTTP_HEADER"
    _get "$_ge_url" "$_ge_onlyheader" >"$_ge_header.out" 2>/dev/null
    _ge_rc="$?"
    if grep "^wget:" "$_ge_header.out" >/dev/null; then
      _ge_rc="wget message on stdout"
    fi
    _ge_code="$(_ge_status "$HTTP_HEADER")"
    #with onlyheader the headers are printed too
    if [ "$_ge_onlyheader" ] && [ "$(_ge_status "$_ge_header.out")" != "$_ge_code" ]; then
      _ge_rc="other headers on stdout"
    fi
    printf '%s|%s' "$_ge_rc" "$_ge_code"
  )
}

#_get must report a request that failed. Under wget it returned the status of
#the sed that ran after wget, so it was 0 even with nobody listening. An
#answer with an error status is not a failure: curl returns 0 for it, wget 8,
#or 6 for a 401, and busybox wget 1, the same as for a refused connection, so
#only its message tells the two apart. That one is replaced by a stub, few
#hosts have it.
#With onlyheader, wget must print the headers and leave them in $HTTP_HEADER,
#like curl does. It printed them at DEBUG 2 only, and never wrote the file.
le_test_get_exit_code() {
  lehome="$DEFAULT_HOME"

  if ! grep "as the server returned an error response" "$lehome/$PROJECT_ENTRY" >/dev/null; then
    _info "Skipped, _get does not return the exit status of wget in this branch"
    return 0
  fi

  _ge_header="$(pwd)/get_exit_code.header"
  _ge_busybox="$(pwd)/get_exit_code.busybox.sh"
  cat >"$_ge_busybox" <<'GEEOF'
for _url in "$@"; do
  :
done
case "$_url" in
*:1/)
  #a header must not pass for the message of wget
  echo "  X-Note: wget: server returned error: HTTP/1.1 404 Not Found" >&2
  echo "wget: can't connect to remote host (127.0.0.1): Connection refused" >&2
  ;;
*/gnu401)
  echo "  HTTP/1.1 401 Unauthorized" >&2
  exit 6
  ;;
*)
  echo "  HTTP/1.1 404 Not Found" >&2
  #the echo of some shells stops at the backslash c
  printf '%s\n' '  X-Path: C:\cache' >&2
  echo "wget: server returned error: HTTP/1.1 404 Not Found" >&2
  ;;
esac
exit 1
GEEOF

  _pf_responder="$(pwd)/get_exit_code.responder.sh"
  cat >"$_pf_responder" <<'GREOF'
while IFS= read -r _line; do
  _line="$(printf '%s' "$_line" | tr -d '\r')"
  if [ -z "$_line" ]; then
    break
  fi
done
printf 'HTTP/1.1 %s Error\r\nContent-Length: 5\r\nConnection: close\r\n\r\ngone\n' "$1"
GREOF

  _ge_port=18195
  for _ge_t in curl wget busybox; do
    if [ "$_ge_t" != "busybox" ] && ! command -v "$_ge_t" >/dev/null 2>&1; then
      _info "Skipped $_ge_t: not installed"
      continue
    fi

    #nothing listens on port 1
    for _ge_h in "" onlyheader; do
      _ge_got="$(_ge_get "$_ge_t" "http://127.0.0.1:1/" "$_ge_h")"
      _ge_verdict="$_ge_t $_ge_h returned $_ge_got"
      case "$_ge_got" in
      "127|") ;;
      [1-9]"|" | [1-9][0-9]"|")
        _ge_verdict="failed"
        ;;
      esac
      _assertText "failed" "$_ge_verdict"  ||  return
    done

    if [ "$_ge_t" = "busybox" ]; then
      for _ge_h in "" onlyheader; do
        _assertText "0|404" "$(_ge_get busybox "http://127.0.0.1:$_ge_port/" "$_ge_h")"  ||  return
        _assertText "0|401" "$(_ge_get busybox "http://127.0.0.1:$_ge_port/gnu401" "$_ge_h")"  ||  return
      done
      continue
    fi

    if ! command -v socat >/dev/null 2>&1; then
      _info "Skipped the error answers: socat is not installed"
      continue
    fi
    for _ge_h in "" onlyheader; do
      for _ge_s in 200 404 401; do
        _pf_serve "$_ge_port" "$_ge_s"
        _ge_n=0
        _ge_got=""
        #retry until the listener answers, see _pf_post
        while [ "$_ge_n" -lt 30 ] && [ -z "${_ge_got#*|}" ]; do
          _ge_n=$((_ge_n + 1))
          _ge_got="$(_ge_get "$_ge_t" "http://127.0.0.1:$_ge_port/" "$_ge_h")"
          if [ -z "${_ge_got#*|}" ]; then
            sleep 1
          fi
        done
        kill "$_pf_pid" 2>/dev/null
        _assertText "0|$_ge_s" "$_ge_got"  ||  return
        if [ "$_ge_s" = "200" ]; then
          #onlyheader must not print the body
          _ge_want="body"
          if [ "$_ge_h" ]; then
            _ge_want="no body"
          fi
          _ge_verdict="no body"
          if grep "^gone" "$_ge_header.out" >/dev/null; then
            _ge_verdict="body"
          fi
          _assertText "$_ge_want" "$_ge_verdict"  ||  return
        fi
        _ge_port=$((_ge_port + 1))
      done
    done
  done
  rm -f "$_pf_responder" "$_ge_busybox" "$_ge_header" "$_ge_header.out"
}

#Fetch a url into a file, retrying until it answers. The standalone server
#is started in the background, and how long it needs before it accepts a
#connection is a property of the host, not of what this test asserts: on
#Haiku there is no socat, so acme.sh falls back to python, and python3
#alone takes about three seconds to start there. A fixed `sleep 3` sat
#right on that boundary and made the test fail most days.
_lb_fetch() {
  _lbf_url="$1"
  _lbf_out="$2"
  _lbf_n=0
  while [ "$_lbf_n" -lt 30 ]; do
    _lbf_n=$((_lbf_n + 1))
    curl -s -g --max-time 5 "$_lbf_url" >"$_lbf_out" 2>/dev/null
    if [ -s "$_lbf_out" ]; then
      return 0
    fi
    sleep 1
  done
  return 1
}

le_test_startserver_listen_both() {
  lehome="$DEFAULT_HOME"

  #issue #7185: the standalone server must listen on ipv4 and ipv6 at the
  #same time by default, otherwise an order with an ipv4 and an ipv6
  #identifier can never pass both http-01 challenges. socat only binds
  #ipv4 unless it is told otherwise, so this is a real regression guard.
  #A host without ipv6 must still end up with the ipv4 listener: the ipv6
  #socket is best effort, and ipv4-mapped ipv6 addresses are not portable
  #(OpenBSD does not support them at all), hence one socket per family.
  _lb_port="18080"
  _lb_v4="$(pwd)/listen_both.v4"
  _lb_v6="$(pwd)/listen_both.v6"
  _lb_log="$(pwd)/listen_both.log"
  rm -f "$_lb_v4" "$_lb_v6" "$_lb_log"
  #a subshell, so that the sourced acme.sh functions do not replace ours
  (
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    DEBUG=1
    Le_HTTPPort="$_lb_port"
    Le_Listen_V4=""
    Le_Listen_V6=""
    _startserver "listen-both-ok" "" >"$_lb_log" 2>&1
    _lb_fetch "http://127.0.0.1:$_lb_port/" "$_lb_v4"
    #once ipv4 answers the server is up, so ipv6 is a single shot
    curl -s -g --max-time 10 "http://[::1]:$_lb_port/" >"$_lb_v6" 2>/dev/null
    _stopserver "$serverproc"
  )
  _assertText "listen-both-ok" "$(cat "$_lb_v4" 2>/dev/null)"  ||  return
  if [ "$TEST_IPV6" ]; then
    _assertText "listen-both-ok" "$(cat "$_lb_v6" 2>/dev/null)"  ||  return
  fi
  #the ipv6 assertion above needs TEST_IPV6, which the CI never sets, so also
  #assert that a second family was set up at all: socat gets a TCP6-LISTEN
  #socket next to the TCP4-LISTEN one, the python fallback binds 0.0.0.0 and
  #:: from one list. Without this a return to a single listener goes unnoticed.
  _lb_log_text="$(cat "$_lb_log" 2>/dev/null)"
  _lb_dual=single
  case "$_lb_log_text" in
  *TCP6-LISTEN*) _lb_dual=dual ;;
  esac
  case "$_lb_log_text" in
  *"0.0.0.0,::"*) _lb_dual=dual ;;
  esac
  _assertText "dual" "$_lb_dual"  ||  return
  rm -f "$_lb_v4" "$_lb_v6" "$_lb_log"

  #--listen-v4 stays a single family, it must not answer on ipv6
  (
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    Le_HTTPPort="$_lb_port"
    Le_Listen_V4="1"
    Le_Listen_V6=""
    _startserver "listen-v4-ok" ""
    _lb_fetch "http://127.0.0.1:$_lb_port/" "$_lb_v4"
    #this one must stay empty, so it cannot be retried
    curl -s -g --max-time 5 "http://[::1]:$_lb_port/" >"$_lb_v6" 2>/dev/null
    _stopserver "$serverproc"
  )
  _assertText "listen-v4-ok" "$(cat "$_lb_v4" 2>/dev/null)"  ||  return
  if [ "$TEST_IPV6" ]; then
    _assertText "" "$(cat "$_lb_v6" 2>/dev/null)"  ||  return
  fi
  rm -f "$_lb_v4" "$_lb_v6"
}

le_test_filter_listen_port() {
  lehome="$DEFAULT_HOME"

  #The standalone port guard ("tcp port X is already used") only fires when
  #_ss finds the listener, and _ss has to read whatever the local netstat or
  #ss prints. Linux and windows print the local address as "addr:port", aix,
  #macos, the bsds and solaris print it as "addr.port"; windows spells the
  #state LISTENING, haiku lower case "listen", everyone else LISTEN. Matching
  #only ":port " plus "LISTENING" made the guard fail open on every bsd:
  #acme.sh carried on and socat failed to bind much later, far less obviously.

  #bsd style: "*.port", state LISTEN. A listener on 18080 must not answer for
  #8080, and an established connection on 8080 is not a listener.
  _flp_bsd='Active Internet connections (including servers)
Proto Recv-Q Send-Q Local Address          Foreign Address       (state)
tcp4       0      0 *.8080                 *.*                   LISTEN
tcp4       0      0 *.18080                *.*                   LISTEN
tcp4       0      0 127.0.0.1.8080         127.0.0.1.51234       ESTABLISHED
tcp6       0      0 *.22                   *.*                   LISTEN'
  _flp_want='tcp4       0      0 *.8080                 *.*                   LISTEN'
  _assertText "$_flp_want" "$(echo "$_flp_bsd" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return
  _flp_want='tcp6       0      0 *.22                   *.*                   LISTEN'
  _assertText "$_flp_want" "$(echo "$_flp_bsd" | $lehome/$PROJECT_ENTRY _filter_listen_port 22)"  ||  return

  #a free port and a missing port argument must both print nothing at all, so
  #the caller keeps treating the port as available instead of erroring out
  _assertText "" "$(echo "$_flp_bsd" | $lehome/$PROJECT_ENTRY _filter_listen_port 99)"  ||  return
  _assertText "" "$(echo "$_flp_bsd" | $lehome/$PROJECT_ENTRY _filter_listen_port '')"  ||  return

  #solaris and illumos: "*.port" again, but the state is the last column and
  #the lines have no "tcp" prefix at all
  _flp_sol='TCP: IPv4
   Local Address        Remote Address    Swind Send-Q Rwind Recv-Q    State
-------------------- -------------------- ----- ------ ----- ------ -----------
      *.8080               *.*                0      0 128000      0 LISTEN
      *.22                 *.*                0      0 128000      0 LISTEN'
  _flp_want='      *.8080               *.*                0      0 128000      0 LISTEN'
  _assertText "$_flp_want" "$(echo "$_flp_sol" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return

  #linux ss: the state is the first column and ipv6 shows up as "[::]:port"
  _flp_ss='State   Recv-Q  Send-Q   Local Address:Port    Peer Address:Port  Process
LISTEN  0       4096           0.0.0.0:8080         0.0.0.0:*      users:(("socat",pid=11,fd=5))
LISTEN  0       4096              [::]:22              [::]:*      users:(("sshd",pid=22,fd=3))'
  _flp_want='LISTEN  0       4096           0.0.0.0:8080         0.0.0.0:*      users:(("socat",pid=11,fd=5))'
  _assertText "$_flp_want" "$(echo "$_flp_ss" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return
  _flp_want='LISTEN  0       4096              [::]:22              [::]:*      users:(("sshd",pid=22,fd=3))'
  _assertText "$_flp_want" "$(echo "$_flp_ss" | $lehome/$PROJECT_ENTRY _filter_listen_port 22)"  ||  return

  #linux netstat, with the pid column that busybox does not have
  _flp_net='Active Internet connections (only servers)
Proto Recv-Q Send-Q Local Address           Foreign Address         State       PID/Program name
tcp        0      0 0.0.0.0:8080            0.0.0.0:*               LISTEN      1234/socat
tcp6       0      0 :::22                   :::*                    LISTEN      567/sshd'
  _flp_want='tcp        0      0 0.0.0.0:8080            0.0.0.0:*               LISTEN      1234/socat'
  _assertText "$_flp_want" "$(echo "$_flp_net" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return
  _flp_want='tcp6       0      0 :::22                   :::*                    LISTEN      567/sshd'
  _assertText "$_flp_want" "$(echo "$_flp_net" | $lehome/$PROJECT_ENTRY _filter_listen_port 22)"  ||  return

  #windows netstat: "addr:port" but the state is LISTENING
  _flp_win='Active Connections

  Proto  Local Address          Foreign Address        State
  TCP    0.0.0.0:8080           0.0.0.0:0              LISTENING
  TCP    0.0.0.0:18080          0.0.0.0:0              LISTENING
  TCP    127.0.0.1:8080         127.0.0.1:51234        ESTABLISHED'
  _flp_want='  TCP    0.0.0.0:8080           0.0.0.0:0              LISTENING'
  _assertText "$_flp_want" "$(echo "$_flp_win" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return

  #haiku spells the state in lower case ("listen", src/bin/network/netstat)
  _flp_haiku='Proto  Recv-Q Send-Q Local Address        Foreign Address      State        Program
tcp         0      0 0.0.0.0:8080         0.0.0.0:0            listen       285/socat
tcp         0      0 0.0.0.0:22           0.0.0.0:0            listen       111/sshd'
  _flp_want='tcp         0      0 0.0.0.0:8080         0.0.0.0:0            listen       285/socat'
  _assertText "$_flp_want" "$(echo "$_flp_haiku" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return

  #aix netstat -an, already reduced to its tcp lines by _ss
  _flp_aix='tcp4       0      0  *.8080                 *.*                    LISTEN
tcp        0      0  *.22                   *.*                    LISTEN'
  _flp_want='tcp4       0      0  *.8080                 *.*                    LISTEN'
  _assertText "$_flp_want" "$(echo "$_flp_aix" | $lehome/$PROJECT_ENTRY _filter_listen_port 8080)"  ||  return
}

le_test_ss_port_in_use() {
  lehome="$DEFAULT_HOME"

  #_filter_listen_port above only proves the parsing. This one proves that the
  #branch _ss picks on THIS platform really lists listening sockets: on the
  #bsds "netstat -help" advertises "-p protocol", which used to send them down
  #the windows branch, and netbsd's -p prints protocol statistics rather than
  #sockets. A branch that silently matches nothing stays invisible until a
  #user hits "socat: bind: address already in use".
  _ssp_port="18099"
  _ssp_free="$(pwd)/ss_port.free"
  _ssp_used="$(pwd)/ss_port.used"
  _ssp_curl="$(pwd)/ss_port.curl"
  rm -f "$_ssp_free" "$_ssp_used" "$_ssp_curl"

  if ! _exists ss && ! _exists netstat; then
    _info "Skipped, neither ss nor netstat is available"
    return 0
  fi

  #a subshell, so that the sourced acme.sh functions do not replace ours
  (
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    _ss "$_ssp_port" >"$_ssp_free" 2>/dev/null
    Le_HTTPPort="$_ssp_port"
    Le_Listen_V4=""
    Le_Listen_V6=""
    _startserver "ss-port-in-use" "" >/dev/null 2>&1
    #_lb_fetch waits for the server instead of guessing how long it needs
    _lb_fetch "http://127.0.0.1:$_ssp_port/" "$_ssp_curl"
    _ss "$_ssp_port" >"$_ssp_used" 2>/dev/null
    _stopserver "$serverproc"
  )

  #nothing may listen on the port before the server starts, otherwise the
  #assertion below would pass without _ss working at all
  _assertText "" "$(cat "$_ssp_free" 2>/dev/null)"  ||  return

  #if the server never came up, say so here instead of blaming _ss
  _assertText "ss-port-in-use" "$(cat "$_ssp_curl" 2>/dev/null)"  ||  return

  _ssp_text="$(cat "$_ssp_used" 2>/dev/null)"
  _ssp_found=notfound
  #haiku spells the state "listen", windows "LISTENING", everyone else
  #"LISTEN". _filter_listen_port matches it with grep -i, so match both cases
  #here too. Spelled out rather than folded with tr: solaris' /usr/bin/tr is
  #the SVR4 one, where a range needs brackets ("tr '[A-Z]' '[a-z]'") and a
  #bare "A-Z" translates the three literal characters A, - and Z.
  case "$_ssp_text" in
  *LISTEN*"$_ssp_port"* | *"$_ssp_port"*LISTEN*) _ssp_found=ok ;;
  *listen*"$_ssp_port"* | *"$_ssp_port"*listen*) _ssp_found=ok ;;
  esac
  if [ "$_ssp_found" != "ok" ]; then
    _info "uname" "$(uname)"
    _info "_ss output" "$_ssp_text"
  fi
  _assertText "ok" "$_ssp_found"  ||  return
  rm -f "$_ssp_free" "$_ssp_used" "$_ssp_curl"
}

_sh_dns_persist_txt_name() {

  #issue #7168: for a wildcard identifier the persistent TXT record lives at
  #the BASE domain. The wildcard scope comes from 'policy=wildcard' in the
  #record value, not from a "*" label in the record name
  #(draft-ietf-acme-dns-persist-01 sec 4 and 10.2), so the leading "*." must be
  #stripped. Printing _validation-persist.*.example.com sends the user to a
  #name the CA never queries, and issuance fails with "No TXT record found".
  _assertText "_validation-persist.example.com"      "$($lehome/$PROJECT_ENTRY _dns_persist_txt_name '*.example.com')"  ||  return
  _assertText "_validation-persist.example.com"      "$($lehome/$PROJECT_ENTRY _dns_persist_txt_name 'example.com')"  ||  return
  _assertText "_validation-persist.a.b.example.com"  "$($lehome/$PROJECT_ENTRY _dns_persist_txt_name '*.a.b.example.com')"  ||  return

  #only a leading "*." label is stripped, anything else is left untouched
  _assertText "_validation-persist.x.*.example.com"  "$($lehome/$PROJECT_ENTRY _dns_persist_txt_name 'x.*.example.com')"  ||  return

  #no domain must print nothing at all, so callers that guard on an empty
  #result still error out instead of publishing "_validation-persist."
  _assertText ""  "$($lehome/$PROJECT_ENTRY _dns_persist_txt_name '')"  ||  return
  _assertText ""  "$($lehome/$PROJECT_ENTRY _dns_persist_txt_name '*.')"  ||  return
}

_sh_assertcmd_timeout() {

  #dump cmd.log instead of hanging until the CI job limit (issue #4145).
  _act_out="$(LE_CMD_TIMEOUT=5; _assertcmd "sleep 60" 2>&1)"
  _act_ret="$?"
  _act_verdict=ok
  if [ "$_act_ret" = "0" ]; then
    _act_verdict=no_error
  fi
  case "$_act_out" in
  *"timed out after 5 seconds"*) ;;
  *) _act_verdict=no_timeout_message ;;
  esac
  _assertText "ok" "$_act_verdict" || return

  #a fast successful command must still pass under the timeout logic
  _assertcmd "echo assertcmd fast path" || return
}

_sh_cleardeployconf() {

  #_cleardeployconf must remove both the SAVED_ prefixed key and the
  #legacy unprefixed key from the domain conf, and keep other keys.
  _cdc_file="$(mktemp)"
  {
    echo "SAVED_DEPLOY_TEST_USER='u1'"
    echo "DEPLOY_TEST_USER='u0'"
    echo "SAVED_DEPLOY_KEEP='k1'"
  } >"$_cdc_file"
  DOMAIN_CONF="$_cdc_file" "$lehome/$PROJECT_ENTRY" _cleardeployconf DEPLOY_TEST_USER >/dev/null 2>&1
  _cdc_out="$(cat "$_cdc_file")"
  rm "$_cdc_file"
  _cdc_cleared=ok
  case "$_cdc_out" in
  *DEPLOY_TEST_USER*) _cdc_cleared=leftover ;;
  esac
  _assertText "ok" "$_cdc_cleared"  ||  return
  _cdc_kept=missing
  case "$_cdc_out" in
  *"SAVED_DEPLOY_KEEP='k1'"*) _cdc_kept=ok ;;
  esac
  _assertText "ok" "$_cdc_kept"  ||  return
}

_sh_mailto_contacts() {
  _assertText '"mailto:a@example.com"' "$(echo "a@example.com" | $lehome/$PROJECT_ENTRY _mailto_contacts)" || return
  _assertText '"mailto:a@example.com","mailto:b@example.net"' "$(echo "a@example.com b@example.net" | $lehome/$PROJECT_ENTRY _mailto_contacts)" || return
  _assertText '"mailto:a@example.com","mailto:b@example.net"' "$(echo "a@example.com,b@example.net" | $lehome/$PROJECT_ENTRY _mailto_contacts)" || return
  _assertText '"mailto:a@example.com","mailto:b@example.net"' "$(echo "a@example.com, b@example.net" | $lehome/$PROJECT_ENTRY _mailto_contacts)" || return
  #empty input must produce empty output so callers can guard on emptiness
  _assertText "" "$(echo "" | $lehome/$PROJECT_ENTRY _mailto_contacts)" || return
}

_sh_isIPv4() {

  #_isIPv4 must accept only well-formed dotted quads, and a "*" segment
  #must not glob against files in the current directory (issue 4971);
  #the test dir contains a file named "1" to catch exactly that.
  _ipv4_dir="$(mktemp -d)"
  touch "$_ipv4_dir/1"
  _ipv4_got=""
  for _ipv4_case in '1.2.3.4' '255.255.255.255' '0.0.0.0' '*.*.*.*' '1.2.3' '1.2.3.4.5' '256.1.1.1' 'a.b.c.d' '1..2.3' '12' ''; do
    if (cd "$_ipv4_dir" && "$lehome/$PROJECT_ENTRY" _isIPv4 "$_ipv4_case") >/dev/null 2>&1; then
      _ipv4_got="${_ipv4_got}Y"
    else
      _ipv4_got="${_ipv4_got}N"
    fi
  done
  rm "$_ipv4_dir/1"
  # _isIPv4 runs acme.sh with the temp dir as cwd, so acme.sh appends its run
  # log to the relative $LOG_FILE ("le_test_isIPv4.log") inside that dir;
  # remove it too, otherwise rmdir fails with "Directory not empty".
  [ -f "$_ipv4_dir/$LOG_FILE" ] && rm "$_ipv4_dir/$LOG_FILE"
  rmdir "$_ipv4_dir"
  _assertText "YYYNNNNNNNN" "$_ipv4_got"  ||  return
}

_sh_is_valid_cn() {

  #_is_valid_cn gates the CN slot of the CSR subject: at most 64 chars
  #(RFC 5280 ub-common-name), never an IP address, never empty, so that
  #_createcsr omits the CN instead of failing inside openssl on long
  #FQDNs (issue 4867). Cases: normal, 63, 64, 65 chars, IPv4, IPv6, empty.
  _cn_got=""
  for _cn_case in 'example.com' 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.example.org' 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.example.org' 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.example.org' '1.2.3.4' '2001:db8::1' ''; do
    if "$lehome/$PROJECT_ENTRY" _is_valid_cn "$_cn_case" >/dev/null 2>&1; then
      _cn_got="${_cn_got}Y"
    else
      _cn_got="${_cn_got}N"
    fi
  done
  _assertText "YYYNNNN" "$_cn_got"  ||  return
}

_sh_parse_authorizations() {

  #IPv6 server URLs: brackets inside the URLs must not truncate the array
  _j6='{"id":"x","status":"pending","identifiers":[{"type":"dns","value":"a.example.com"},{"type":"dns","value":"b.example.com"}],"authorizations":["https://[2001:db8::1]/acme/authz/AAA","https://[2001:db8::1]/acme/authz/BBB"],"finalize":"https://[2001:db8::1]/acme/order/x/finalize"}'
  _assertText "https://[2001:db8::1]/acme/authz/AAA,https://[2001:db8::1]/acme/authz/BBB" "$(echo "$_j6" | $lehome/$PROJECT_ENTRY _authorizations_from_order)"  ||  return

  #hostname, single entry
  _jh='{"status":"pending","authorizations":["https://acme-v02.api.letsencrypt.org/acme/authz/CCC"],"finalize":"https://acme-v02.api.letsencrypt.org/acme/finalize/1/2"}'
  _assertText "https://acme-v02.api.letsencrypt.org/acme/authz/CCC" "$(echo "$_jh" | $lehome/$PROJECT_ENTRY _authorizations_from_order)"  ||  return

  #IPv4 with spaces around the array elements
  _j4='{"status":"pending","authorizations": [ "https://10.0.0.1/acme/authz/DDD" , "https://10.0.0.1/acme/authz/EEE" ],"finalize":"https://10.0.0.1/f"}'
  _assertText "https://10.0.0.1/acme/authz/DDD,https://10.0.0.1/acme/authz/EEE" "$(echo "$_j4" | $lehome/$PROJECT_ENTRY _authorizations_from_order)"  ||  return

  #escaped slashes are handled by _json_decode before parsing
  _je='{"authorizations":["https:\/\/[2001:db8::1]\/acme\/authz\/FFF"]}'
  _assertText "https://[2001:db8::1]/acme/authz/FFF" "$(echo "$_je" | $lehome/$PROJECT_ENTRY _json_decode | $lehome/$PROJECT_ENTRY _authorizations_from_order)"  ||  return

  #error response without an authorizations field must produce empty output
  _jerr='{"type":"urn:ietf:params:acme:error:malformed","detail":"some [bad] thing","status":400}'
  _assertText "" "$(echo "$_jerr" | $lehome/$PROJECT_ENTRY _authorizations_from_order)"  ||  return
}

#CN, SAN list -> generate a CSR and print the parsed alt names
#same key/subj/config pattern as _createcsr: NetBSD openssl has no default
#/etc/openssl/openssl.cnf and aborts on -newkey with a dn section
__gen_csr_and_read_altnames() {
  __csr_cn="$1"
  __csr_san="$2"
  __csr_tmp="/tmp/le_test_csr.$$"
  mkdir -p "$__csr_tmp"
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\nreq_extensions = v3_req\n[ v3_req ]\nsubjectAltName=%s\n" "$__csr_san" >"$__csr_tmp/req.conf"
  openssl genrsa 2048 >"$__csr_tmp/t.key" 2>/dev/null
  openssl req -new -sha256 -key "$__csr_tmp/t.key" -subj "/CN=$__csr_cn" -config "$__csr_tmp/req.conf" -out "$__csr_tmp/t.csr" >/dev/null 2>&1
  $lehome/$PROJECT_ENTRY _readSubjectAltNamesFromCSR "$__csr_tmp/t.csr"
}


_sh_read_altnames_from_csr() {

  #wildcard subject present in SAN must be removed, not duplicated (issue 5251:
  #the '*' was taken as a regex operator so the match never succeeded)
  _assertText "www.example.com" "$(__gen_csr_and_read_altnames "*.example.com" "DNS:*.example.com,DNS:www.example.com")"  ||  return

  #plain subject present in SAN is removed
  _assertText "www.example.com" "$(__gen_csr_and_read_altnames "example.com" "DNS:example.com,DNS:www.example.com")"  ||  return

  #subject not in SAN: list must be unchanged
  _assertText "www.example.com" "$(__gen_csr_and_read_altnames "example.com" "DNS:www.example.com")"  ||  return
}

#keylength -> make a key and a CSR for it, print the key length read from the CSR
__gen_csr_and_read_keylength() {
  __kcsr_tmp="/tmp/le_test_kcsr.$$"
  mkdir -p "$__kcsr_tmp"
  rm -f "$__kcsr_tmp/t.key" "$__kcsr_tmp/t.csr"
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$__kcsr_tmp/req.conf"
  $lehome/$PROJECT_ENTRY _createkey "$1" "$__kcsr_tmp/t.key" >/dev/null 2>&1
  openssl req -new -sha256 -key "$__kcsr_tmp/t.key" -subj "/CN=example.com" -config "$__kcsr_tmp/req.conf" -out "$__kcsr_tmp/t.csr" >/dev/null 2>&1
  $lehome/$PROJECT_ENTRY _readKeyLengthFromCSR "$__kcsr_tmp/t.csr"
}

#Where egrep has no -o (Oracle Solaris) _egrep_o falls back to sed, which took
#the ^ of a ^-anchored pattern as a literal: the key length came back empty.
_sh_read_keylength_from_csr() {
  _assertText "prime256v1" "$(__gen_csr_and_read_keylength ec-256)"  ||  return
  _assertText "secp384r1" "$(__gen_csr_and_read_keylength ec-384)"  ||  return
  _assertText "2048" "$(__gen_csr_and_read_keylength 2048)"  ||  return
}


le_test_send_notify_clears_headers() {

  #the dns/deploy hooks export _H1.._H5 in the main process and notify
  #hooks run in a subshell that inherits them, so _send_notify must clear
  #the slots: a stale Authorization header from another service must not
  #leak into the notify request
  _nh_out="/tmp/le_test_notify_h.$$"
  mkdir -p "$lehome/notify"
  printf 'le_hooktest_send() {\n  printf "H1=%%s|H2=%%s|H3=%%s|H4=%%s|H5=%%s" "$_H1" "$_H2" "$_H3" "$_H4" "$_H5" >"$LE_TEST_NOTIFY_OUT"\n  return 0\n}\n' >"$lehome/notify/le_hooktest.sh"
  LE_WORKING_DIR="$lehome" LE_TEST_NOTIFY_OUT="$_nh_out" \
    _H1="Authorization: Bearer leaked-token" _H2="X-Stale: 2" _H3="X-Stale: 3" _H4="X-Stale: 4" _H5="X-Stale: 5" \
    "$lehome/$PROJECT_ENTRY" _send_notify "subject" "content" "le_hooktest" 0 >/dev/null 2>&1
  _assertText "H1=|H2=|H3=|H4=|H5=" "$(cat "$_nh_out" 2>/dev/null)"  ||  return
}


#Temp dir for the two cases below, with a curl that only prints the wanted reply.
#hostname is a stub as well, because the opsgenie hook runs "hostname -f".
_snr_setup() {
  _snr_dir="$(_kl_tmphome)"
  [ "$_snr_dir" ] || { __fail "Cannot create a temp dir for --set-notify."; return 1; }
  mkdir "$_snr_dir/bin" "$_snr_dir/conf"  ||  return
  printf "%s\n" '#!/bin/sh' 'cat "$SNR_REPLY"' >"$_snr_dir/bin/curl"
  printf "%s\n" '#!/bin/sh' 'echo letest' >"$_snr_dir/bin/hostname"
  chmod +x "$_snr_dir/bin/curl" "$_snr_dir/bin/hostname"
}

#hooks reply
#Prints the exit status of --set-notify and the saved hook: "mail" is the old one
_snr_set_notify() {
  printf "%s" "$2" >"$_snr_dir/reply"
  printf "%s\n" "NOTIFY_HOOK='mail'" >"$_snr_dir/conf/account.conf"
  _snr_rc=0
  PATH="$_snr_dir/bin:$PATH" SNR_REPLY="$_snr_dir/reply" ACME_USE_WGET=0 TMPDIR="$_snr_dir" \
    CA_HOME="" CA_CONF="" ACCOUNT_CONF_PATH="" ACCOUNT_KEY_PATH="" HTTP_HEADER="" \
    DEBUG="" LOG_FILE="" SYS_LOG="" NOTIFY_LEVEL="" OPSGENIE_REGION="" \
    OPSGENIE_PRIORITY_SUCCESS="" OPSGENIE_PRIORITY_ERROR="" OPSGENIE_PRIORITY_SKIP="" \
    DISCORD_WEBHOOK_URL="https://discord.invalid/api/webhooks/1/token" \
    GOTIFY_URL="https://gotify.invalid" GOTIFY_TOKEN=token OPSGENIE_API_KEY=key \
    "$lehome/$PROJECT_ENTRY" --set-notify --notify-hook "$1" --config-home "$_snr_dir/conf" >"$_snr_dir/out" 2>&1  ||  _snr_rc="$?"
  echo "$_snr_rc $(sed -n "s/^NOTIFY_HOOK='\(.*\)'\$/\1/p" "$_snr_dir/conf/account.conf")"
}

_snr_discord_ok='{"type":0,"content":"Hello","id":"1320000000000000001","channel_id":"1320000000000000002"}'

#A message that the service rejects must fail --set-notify, and the hook must
#not be saved (PR 7553). The replies are those of the live services or their docs.
#The skip guard looks for the line that _sh_set_notify_missing_hook tests, and
#the guard there for one that is tested here: a lost check is not a skip.
_sh_set_notify_rejected() {
  if [ "$(grep -c "_send_err=1" "$lehome/$PROJECT_ENTRY")" -lt 2 ]; then
    _info "Skipped, --set-notify accepts a rejected message in this branch"
    return 0
  fi
  _snr_setup  ||  return
  _assertText "0 discord" "$(_snr_set_notify discord "$_snr_discord_ok")"  ||  return
  _assertText "1 mail" "$(_snr_set_notify discord '{"message": "Unknown Webhook", "code": 10015}')"  ||  return
  _assertText "0 gotify" "$(_snr_set_notify gotify '{"id":25,"appid":5,"message":"Hello","title":"Hello","priority":0,"date":"2026-12-29T02:00:00Z"}')"  ||  return
  _assertText "1 mail" "$(_snr_set_notify gotify '{"error":"Unauthorized","errorCode":401,"errorDescription":"you need to provide a valid access token"}')"  ||  return
  _assertText "0 opsgenie" "$(_snr_set_notify opsgenie '{"result":"Request will be processed","took":0.302,"requestId":"43a29c5c-3dbf-4fa4-9c26-f4f71023e120"}')"  ||  return
  _assertText "1 mail" "$(_snr_set_notify opsgenie '{"message":"Could not authenticate","took":0.001,"requestId":"43a29c5c-3dbf-4fa4-9c26-f4f71023e120"}')"  ||  return
  #an empty reply is no accepted message either
  for _snr_h in discord gotify opsgenie; do
    _assertText "1 mail" "$(_snr_set_notify "$_snr_h" "")"  ||  return
  done
}

#The same for a hook name without a file, alone and next to a good one (PR 7553)
_sh_set_notify_missing_hook() {
  if ! grep "_contains" "$lehome/notify/discord.sh" >/dev/null 2>&1; then
    _info "Skipped, --set-notify accepts a missing hook in this branch"
    return 0
  fi
  _snr_setup  ||  return
  _assertText "1 mail" "$(_snr_set_notify nosuchhook "$_snr_discord_ok")"  ||  return
  _assertText "1 mail" "$(_snr_set_notify discord,nosuchhook "$_snr_discord_ok")"  ||  return
  _assertText "1 mail" "$(_snr_set_notify nosuchhook,discord "$_snr_discord_ok")"  ||  return
  #the good one was still tried
  _assertText "1" "$(grep -c "discord send success" "$_snr_dir/out")"  ||  return
}

#OpsGenie merges alerts with the same alias, so the alias must name the message.
#The base64 of BusyBox has no --wrap: the hook must not need a base64 program.
#The skip guard looks for a line of PR 7553, which came shortly before.
_sh_opsgenie_alias() {
  if ! grep '_contains "[$]response" .*result' "$lehome/notify/opsgenie.sh" >/dev/null 2>&1; then
    _info "Skipped, the opsgenie hook of this branch needs GNU base64"
    return 0
  fi
  _snr_setup  ||  return
  #keeps the arguments of the last request
  printf "%s\n" '#!/bin/sh' 'printf "%s\n" "$@" >"$SNR_REPLY.args"' 'cat "$SNR_REPLY"' >"$_snr_dir/bin/curl"
  printf "%s\n" '#!/bin/sh' 'exit 1' >"$_snr_dir/bin/base64"
  chmod +x "$_snr_dir/bin/base64"
  export NOTIFY_SOURCE=letest
  _assertText "0 opsgenie" "$(_snr_set_notify opsgenie '{"result":"Request will be processed"}')"  ||  return
  _oga_alias="$(sed -n 's/^ *"alias": "\(.*\)",$/\1/p' "$_snr_dir/reply.args")"
  #the date at the end becomes a fixed word
  _assertText "acme.sh-letest-Hello,_this_is_a_notification_from_acme.sh_by_letest-date" "$(echo "$_oga_alias" | "$lehome/$PROJECT_ENTRY" _dbase64 | sed 's/-20[0-9][0-9][0-9][0-9][0-9][0-9]$/-date/')"  ||  return
}


#the ACCOUNT_EMAIL that --install -m leaves in account.conf is sourced by
#_initpath after the command line was parsed, so it used to shadow -m: a
#"--update-account -m new" sent the old address and still reported success.
#The order is now -m, then the per-CA CA_EMAIL, then the global one, and a
#newAccount for an existing key (200) must not touch the saved address
#(PR 7250)
_aep_cleanup() {
  ACCOUNT_CONF_PATH="$_aep_conf" "$lehome/$PROJECT_ENTRY" _clearaccountconf ACCOUNT_EMAIL
}

le_test_account_email_precedence() {
  lehome="$DEFAULT_HOME"
  if [ "$NO_ACCOUNT_UPDATE" ]; then
    _info "Skipped by NO_ACCOUNT_UPDATE: the CA does not support account changes"
    return 0
  fi
  _aep_conf="$lehome/account.conf"
  _aep_global="letest-global@acme.sh"
  _aep_cli="letest-cli@acme.sh"
  _aep_other="letest-other@acme.sh"

  _assertcmd "$lehome/$PROJECT_ENTRY --register-account --server \"$TEST_ACME_Server\"" || return

  #-m accepts multiple mailboxes (comma or space separated); the whole
  #list must be persisted verbatim (issue 4673: the CA-side contact was
  #updated but the ca conf kept the old CA_EMAIL)
  _aep_list="letest-uae1@acme.sh,letest-uae2@acme.sh"
  _assertcmd "$lehome/$PROJECT_ENTRY --update-account -m \"$_aep_list\" --server \"$TEST_ACME_Server\"" || return
  if [ -z "$(find "$lehome/ca" -name "ca.conf" -exec grep "CA_EMAIL='$_aep_list'" {} \; 2>/dev/null)" ]; then
    __fail "The multi-email list was not saved as CA_EMAIL in the ca conf"
    return 1
  fi

  ACCOUNT_CONF_PATH="$_aep_conf" "$lehome/$PROJECT_ENTRY" _saveaccountconf ACCOUNT_EMAIL "$_aep_global"
  _assertText "$_aep_global" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_aep_conf" ACCOUNT_EMAIL)"  ||  return

  #the command line wins over account.conf
  _assertcmd "$lehome/$PROJECT_ENTRY --update-account -m \"$_aep_cli\" --server \"$TEST_ACME_Server\"" || { _aep_cleanup; return 1; }
  if [ -z "$(find "$lehome/ca" -name "ca.conf" -exec grep "CA_EMAIL='$_aep_cli'" {} \; 2>/dev/null)" ]; then
    _aep_cleanup
    __fail "The -m address was shadowed by the ACCOUNT_EMAIL in account.conf"
    return 1
  fi

  #without -m the saved per-CA address wins over the global one
  _assertcmd "$lehome/$PROJECT_ENTRY --update-account --server \"$TEST_ACME_Server\"" || { _aep_cleanup; return 1; }
  if [ "$(find "$lehome/ca" -name "ca.conf" -exec grep "CA_EMAIL='$_aep_global'" {} \; 2>/dev/null)" ]; then
    _aep_cleanup
    __fail "The global ACCOUNT_EMAIL was pushed over the per-CA CA_EMAIL"
    return 1
  fi

  #the CA answers 200 for an existing key and ignores the contact: the
  #saved address stays and the user is told to use --update-account -m
  _assertcmd "$lehome/$PROJECT_ENTRY --register-account -m \"$_aep_other\" --server \"$TEST_ACME_Server\"" || { _aep_cleanup; return 1; }
  _aep_cleanup
  if [ "$(find "$lehome/ca" -name "ca.conf" -exec grep "CA_EMAIL='$_aep_other'" {} \; 2>/dev/null)" ]; then
    __fail "A newAccount for an existing key overwrote CA_EMAIL"
    return 1
  fi
  if ! grep "email was not changed" cmd.log >/dev/null 2>&1; then
    __fail "No hint that the existing account email was not changed"
    return 1
  fi
}


#env directory: reads _getAccountEmail under the scratch config home and the
#given ACME_DIRECTORY, in a subshell so that the sourced acme.sh functions do
#not replace ours. Everything that steers the answer is set here, none of it
#left to the ambient environment: ACCOUNT_EMAIL (an earlier case may have
#exported it), CA_EMAIL (the ZeroSSL workflow sets it for the whole job) and
#ACME_DIRECTORY, which decides which ca.conf under the scratch home is the
#per-CA one -- letting acme.sh derive that path itself, rather than pointing
#CA_CONF at a file by hand, is what a real run does.
#The positional parameters are cleared first: sourcing runs acme.sh's main,
#which would otherwise take them as a command to dispatch.
#The call order is the one a real run has: _process() exports the -m address
#in its option loop, calls __initHome once the loop is over, and the command
#function then calls _initpath. Both of those source account.conf, and both
#have to leave the exported address alone -- going straight to _initpath
#here would miss the __initHome one.
_gae_read() {
  _gae_env="$1"
  _gae_dir="$2"
  (
    LE_CONFIG_HOME="$_gae_home"
    export LE_CONFIG_HOME
    ACCOUNT_EMAIL="$_gae_env"
    export ACCOUNT_EMAIL
    CA_EMAIL=""
    export CA_EMAIL
    ACME_DIRECTORY="$_gae_dir"
    export ACME_DIRECTORY
    set --
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    #sourcing acme.sh runs its main, which leaves ACCOUNT_CONF_PATH set;
    #clear it so __initHome takes the same branch a fresh run takes
    ACCOUNT_CONF_PATH=""
    #_run sets CA_HOME after every case and _initpath keeps a CA_HOME or
    #CA_CONF that is already set: clear both so the per-CA conf comes from
    #LE_CONFIG_HOME and ACME_DIRECTORY, as in a fresh run
    CA_HOME=""
    CA_CONF=""
    __initHome >/dev/null 2>&1
    _initpath >/dev/null 2>&1
    _getAccountEmail 2>/dev/null
  )
}

#The address to put in the account contact comes from three places, and
#_initpath sources account.conf on the way, which used to overwrite the
#live ACCOUNT_EMAIL that -m had exported: the saved address then won over
#both the command line and the per-CA CA_EMAIL. No CA is contacted here,
#only the precedence is read off a scratch config home. The two directory
#urls are never reached either, they only select a ca.conf path: one has a
#CA_EMAIL saved, the other has no ca.conf at all.
le_test_getaccountemail() {
  lehome="$DEFAULT_HOME"

  _gae_home="$(pwd)/gae_home"
  _gae_withca="https://withca.test/directory"
  _gae_noca="https://noca.test/directory"
  mkdir -p "$_gae_home/ca/withca.test/directory"
  printf "ACCOUNT_EMAIL='gae-saved@acme.sh'\n" >"$_gae_home/account.conf"
  printf "CA_EMAIL='gae-perca@acme.sh'\n" >"$_gae_home/ca/withca.test/directory/ca.conf"

  #the -m address survives account.conf, with and without a per-CA address
  _assertText "gae-cli@acme.sh" "$(_gae_read "gae-cli@acme.sh" "$_gae_noca")"  ||  return
  _assertText "gae-cli@acme.sh" "$(_gae_read "gae-cli@acme.sh" "$_gae_withca")"  ||  return

  #without it the per-CA address wins over the global one
  _assertText "gae-perca@acme.sh" "$(_gae_read "" "$_gae_withca")"  ||  return

  #and the global one is still the last resort
  _assertText "gae-saved@acme.sh" "$(_gae_read "" "$_gae_noca")"  ||  return

  rm -f "$_gae_home/account.conf"
  rm -f "$_gae_home/ca/withca.test/directory/ca.conf"
}


_sh_calc_next_renew_time() {

  #the default RenewalDays schedule must never pass the cert expiry
  #(issue 6305): capped at 1 day before endtime, or 1 hour before for
  #certs whose lifetime is 24 hours or less
  _nrt_create=1000000000
  #90-day cert, 60-day schedule: no clamping
  _assertText "1005097600" "$("$lehome/$PROJECT_ENTRY" _calc_next_renew_time "$_nrt_create" 60 "$(_math "$_nrt_create" + 7776000)")"  ||  return
  #7-day cert, 60-day schedule: clamped to endtime - 1 day
  _assertText "1000518400" "$("$lehome/$PROJECT_ENTRY" _calc_next_renew_time "$_nrt_create" 60 "$(_math "$_nrt_create" + 604800)")"  ||  return
  #6-hour cert: clamped to endtime - 1 hour
  _assertText "1000018000" "$("$lehome/$PROJECT_ENTRY" _calc_next_renew_time "$_nrt_create" 60 "$(_math "$_nrt_create" + 21600)")"  ||  return
  #no endtime available: previous fixed-schedule behavior
  _assertText "1005097600" "$("$lehome/$PROJECT_ENTRY" _calc_next_renew_time "$_nrt_create" 60 "")"  ||  return
}


_sh_calc_validto_renew_time() {

  #relative --valid-to scheduling: a negative --days is anchored to the
  #expiry; otherwise renew 1 day before the expiry, or 1 hour before for
  #certs whose lifetime is 24 hours or less
  _cvt_end=1000000000
  #negative days: end - 7 days
  _assertText "999395200" "$("$lehome/$PROJECT_ENTRY" _calc_validto_renew_time "$_cvt_end" -7 "$(_math "$_cvt_end" - 2592000)")"  ||  return
  #positive days (default schedule), 30-day lifetime: end - 1 day
  _assertText "999913600" "$("$lehome/$PROJECT_ENTRY" _calc_validto_renew_time "$_cvt_end" 60 "$(_math "$_cvt_end" - 2592000)")"  ||  return
  #6-hour lifetime: end - 1 hour
  _assertText "999996400" "$("$lehome/$PROJECT_ENTRY" _calc_validto_renew_time "$_cvt_end" 60 "$(_math "$_cvt_end" - 21600)")"  ||  return
  #empty days: end - 1 day
  _assertText "999913600" "$("$lehome/$PROJECT_ENTRY" _calc_validto_renew_time "$_cvt_end" "" "$(_math "$_cvt_end" - 2592000)")"  ||  return

  #the --days/--valid-to gate in _process
  lehome="$DEFAULT_HOME"
  #positive --days with --valid-to: rejected
  if "$lehome/$PROJECT_ENTRY" --list --days 10 --valid-to "+30d" >/dev/null 2>&1; then
    __fail "positive --days with --valid-to must be rejected"
    return 1
  fi
  #any --days with a fixed-date --valid-to: rejected
  if "$lehome/$PROJECT_ENTRY" --list --days -7 --valid-to "2039-01-01T00:00:00Z" >/dev/null 2>&1; then
    __fail "--days with fixed-date --valid-to must be rejected"
    return 1
  fi
  #negative --days with a relative --valid-to: accepted
  _assertcmd "$lehome/$PROJECT_ENTRY --list --days -7 --valid-to \"+30d\""  ||  return
}


_ari_mock_openssl() {
  #Source acme.sh with a no-op so both tests can stub openssl in their subshell.
  set -- :
  # shellcheck source=acme.sh/acme.sh
  . "$DEFAULT_HOME/$PROJECT_ENTRY" >/dev/null || return
  export ACME_OPENSSL_BIN=_ari_openssl
  _ari_openssl() {
    [ "$*" = "rand -hex 4" ] || return 1
    printf "%s\n" "$FAKE_RAND_HEX"
  }
}


_sh_rand_below() {
  _ari_mock_openssl || return

  _assertText "0" "$(FAKE_RAND_HEX=00000000 _rand_below 1)" || return
  _assertText "5" "$(FAKE_RAND_HEX=0000000f _rand_below 10)" || return
  _assertText "47" "$(FAKE_RAND_HEX=7fffffff _rand_below 100)" || return
  _assertText "47" "$(FAKE_RAND_HEX=ffffffff _rand_below 100)" || return

  #Without an explicit fallback time, use the current time.
  _time() { printf "%s" 604805; }
  _assertText "5" "$(FAKE_RAND_HEX='' _rand_below 604800)" || return
  _assertText "5" "$(FAKE_RAND_HEX=abcd _rand_below 604800)" || return
  _assertText "5" "$(FAKE_RAND_HEX=not-ahex _rand_below 604800)" || return
}


_sh_calc_ari_renew_time() {
  _ari_mock_openssl || return

  #0x1900 gives an offset of 6400. The time-based fallback gives 6401.
  FAKE_RAND_HEX=00001900
  _cart_s=1000000000
  _cart_e=1000172800
  _cart_n=1000000001
  _assertText "1000006400" "$(_calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" 1005000000 "")" || return
  #no --days or --valid-to: the window wins even when it renews later than
  #the schedule it replaces
  _assertText "1000006400" "$(_calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" 999000000 "")" || return
  #pinned by --days or --valid-to: an earlier window still wins, so the CA can
  #pull an urgent renewal forward
  _assertText "1000006400" "$(_calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" 1005000000 1)" || return
  #pinned: a later window is ignored and the schedule the user asked for stands
  _assertText "" "$(_calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" 999000000 1)" || return
  #pinned: the same time is not earlier, so it is ignored as well
  _assertText "" "$(_calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" 1000006400 1)" || return
  #pinned but nothing to compare against yet: the window is taken
  _assertText "1000006400" "$(_calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" "" 1)" || return
  #a window with no width at all yields no time, pinned or not
  _assertText "" "$(_calc_ari_renew_time "$_cart_s" "$_cart_s" "$_cart_n" 999000000 "")" || return
  #an ARI response that parsed to nothing yields no time either
  _assertText "" "$(_calc_ari_renew_time "" "" "$_cart_n" 999000000 "")" || return
  #If openssl fails, use the time supplied by the caller.
  _assertText "1000006401" "$(ACME_OPENSSL_BIN=false _calc_ari_renew_time "$_cart_s" "$_cart_e" "$_cart_n" 1005000000 "")" || return
}


_sh_strip_blank_lines() {
  #the certs of a chain must be stored back to back: some CAs (Let's Encrypt)
  #separate them with a blank line, others (ZeroSSL) don't (issue 1940)
  _sbl_chain="-----BEGIN CERTIFICATE-----
leaf
-----END CERTIFICATE-----

-----BEGIN CERTIFICATE-----
intermediate
-----END CERTIFICATE-----
"
  _sbl_expected="-----BEGIN CERTIFICATE-----
leaf
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
intermediate
-----END CERTIFICATE-----"
  _assertText "$_sbl_expected" "$(printf "%s" "$_sbl_chain" | "$lehome/$PROJECT_ENTRY" _strip_blank_lines)"  ||  return

  #a chain without blank lines is passed through unchanged
  #(the input must end with a newline: Solaris sed silently drops a final
  #line that is not newline-terminated; real callers pipe via echo)
  _assertText "$_sbl_expected" "$(printf "%s\n" "$_sbl_expected" | "$lehome/$PROJECT_ENTRY" _strip_blank_lines)"  ||  return

  #whitespace-only separator lines are removed too
  _sbl_ws=$(printf -- '-----BEGIN CERTIFICATE-----\nleaf\n-----END CERTIFICATE-----\n \t\n-----BEGIN CERTIFICATE-----\nintermediate\n-----END CERTIFICATE-----\n')
  _assertText "$_sbl_expected" "$(printf "%s\n" "$_sbl_ws" | "$lehome/$PROJECT_ENTRY" _strip_blank_lines)"  ||  return

  #the base64 body of a real cert is not touched
  _assertText "3" "$(printf -- '-----BEGIN CERTIFICATE-----\nMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A\n-----END CERTIFICATE-----\n' | "$lehome/$PROJECT_ENTRY" _strip_blank_lines | wc -l | tr -d ' ')"  ||  return

  #empty input stays empty
  _assertText "" "$(printf "" | "$lehome/$PROJECT_ENTRY" _strip_blank_lines)"  ||  return
}


_sh_pem_certs_only() {
  _pco_leaf="$BEGIN_CERT
MIIBleaf
$END_CERT"
  _pco_ca="$BEGIN_CERT
MIIBca
$END_CERT"
  _pco_expected="$_pco_leaf
$_pco_ca"

  #store the certificates back to back, including for CRLF responses
  _assertText "$_pco_expected" "$(printf "%s\n\n%s\n" "$_pco_leaf" "$_pco_ca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return
  _assertText "$_pco_expected" "$(printf "%s\r\n" "$BEGIN_CERT" "MIIBleaf" "$END_CERT" "" "$BEGIN_CERT" "MIIBca" "$END_CERT" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return

  #discard text outside the blocks and discard malformed or incomplete blocks
  _assertText "$_pco_expected" "$(printf "%s\n" "preamble" "$_pco_leaf" "extra text" "$_pco_ca" "'\$(touch x)'" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return
  _assertText "$_pco_ca" "$(printf "%s\n" "$BEGIN_CERT" "MIIBleaf" "MII'Bbad" "$END_CERT" "$_pco_ca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return
  _assertText "$_pco_ca" "$(printf "%s\n" "$BEGIN_CERT" "MIIBleaf" "" "$END_CERT" "$BEGIN_CERT" "$END_CERT" "$_pco_ca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return
  _assertText "$_pco_leaf" "$(printf "%s\n" "$_pco_leaf" "$BEGIN_CERT" "MIIBca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return
  _assertText "$_pco_leaf" "$(printf "%s" "$_pco_leaf" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return
  _assertText "" "$(printf "" | "$lehome/$PROJECT_ENTRY" _pem_certs_only)"  ||  return

  #the status: 0 for complete blocks, with or without text outside them; 1
  #for a block that is not closed, broken by another line or empty, so an
  #incomplete download is not taken for a leaf-only cert
  printf "%s\n" "preamble" "$_pco_leaf" "extra text" "$_pco_ca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "0" "$?"  ||  return
  printf "%s\r\n" "$BEGIN_CERT" "MIIBleaf" "$END_CERT" "" "$BEGIN_CERT" "MIIBca" "$END_CERT" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "0" "$?"  ||  return
  printf "" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "0" "$?"  ||  return
  printf "%s\n" "$_pco_leaf" "$BEGIN_CERT" "MIIBca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  printf "%s\n" "$BEGIN_CERT" "MIIBleaf" "MII'Bbad" "$END_CERT" "$_pco_ca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  printf "%s\n" "$BEGIN_CERT" "MIIBleaf" "$_pco_ca" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  printf "%s\n" "$_pco_leaf" "$BEGIN_CERT" "$END_CERT" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  #a BEGIN line cut short or malformed, or an END line outside a block, is an
  #incomplete download; a line of dashes is text
  printf "%s\n" "$_pco_leaf" "${BEGIN_CERT%-}" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  printf "%s\n" "$_pco_leaf" "$BEGIN_CERT " "MIIBca" "$END_CERT" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  _pco_tab="$(printf '\t')"
  for _pco_tail in " $BEGIN_CERT" "$_pco_tab$BEGIN_CERT" "-----BEGIN CERT" " -----BEGIN CERT" "-----BEGIN CERT " "-----BEGIN CERT$_pco_tab" "-----END CERT" "$END_CERT-" "$_pco_tab-----END"; do
    printf "%s\n" "$_pco_leaf" "$_pco_tail" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
    _assertText "1 [$_pco_tail]" "$? [$_pco_tail]"  ||  return
  done
  for _pco_tail in "------" "-----Example-----" " text -----"; do
    printf "%s\n" "$_pco_leaf" "$_pco_tail" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
    _assertText "0 [$_pco_tail]" "$? [$_pco_tail]"  ||  return
  done
  printf "%s\n" "$_pco_leaf" "$END_CERT" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "1" "$?"  ||  return
  printf "%s\n" "-----" "$_pco_leaf" "-----" | "$lehome/$PROJECT_ENTRY" _pem_certs_only >/dev/null
  _assertText "0" "$?"  ||  return
}

_sh_downloaded_certs() {
  _dlc_leaf="$BEGIN_CERT
MIIBleaf
$END_CERT"
  #the last status line counts, a header named HTTP-... does not; no status
  #line is what HEAD accepted
  for _dlc_h in "" "HTTP/1.1 200 OK" "HTTP/2 200" "HTTP/1.1 200 OK
HTTP-Request-Id: 400" "HTTP/1.1 100 Continue
HTTP/1.1 200 OK"; do
    _assertText "$_dlc_leaf" "$("$lehome/$PROJECT_ENTRY" _downloaded_certs "$_dlc_leaf" "$_dlc_h")"  ||  return
  done
  #a partial or error status: the download is incomplete
  for _dlc_h in "HTTP/1.1 206 Partial Content" "HTTP/1.1 302 Found" "HTTP/2 400" "HTTP/1.1 503 Service Unavailable" "HTTP/1.1 200 OK
HTTP/1.1 206 Partial Content"; do
    "$lehome/$PROJECT_ENTRY" _downloaded_certs "$_dlc_leaf" "$_dlc_h" >/dev/null
    _assertText "1 [$_dlc_h]" "$? [$_dlc_h]"  ||  return
  done
  #no cert block at all, or an incomplete one
  "$lehome/$PROJECT_ENTRY" _downloaded_certs "text only" "HTTP/1.1 200 OK" >/dev/null
  _assertText "1" "$?"  ||  return
  "$lehome/$PROJECT_ENTRY" _downloaded_certs "$_dlc_leaf
$BEGIN_CERT" "HTTP/1.1 200 OK" >/dev/null
  _assertText "1" "$?"  ||  return
}

_sh_split_cert_chain() {
  _scc_dir="$(_kl_tmphome)"
  [ "$_scc_dir" ] || { __fail "Cannot create a temp dir for _split_cert_chain."; return 1; }
  _scc_leaf="$BEGIN_CERT
MIIBleaf
$END_CERT"
  _scc_ca="$BEGIN_CERT
MIIBca
$END_CERT"

  #a chain: the leaf stays in the cert file, the rest goes to the CA file
  printf "%s\n%s\n" "$_scc_leaf" "$_scc_ca" >"$_scc_dir/cert.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/cert.cer" "$_scc_dir/fullchain.cer" "$_scc_dir/ca.cer"  ||  return
  _assertText "$_scc_leaf" "$(cat "$_scc_dir/cert.cer")"  ||  return
  _assertText "$_scc_ca" "$(cat "$_scc_dir/ca.cer")"  ||  return
  _assertText "$_scc_leaf
$_scc_ca" "$(cat "$_scc_dir/fullchain.cer")"  ||  return

  #no cert at all, or one that does not parse (a broken download): it fails
  #and the files of the earlier chain stay
  : >"$_scc_dir/cert.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/cert.cer" "$_scc_dir/fullchain.cer" "$_scc_dir/ca.cer"
  _assertText "1" "$?"  ||  return
  _assertText "$_scc_ca" "$(cat "$_scc_dir/ca.cer")"  ||  return
  _assertText "$_scc_leaf
$_scc_ca" "$(cat "$_scc_dir/fullchain.cer")"  ||  return
  printf "%s\n" "$_scc_leaf" >"$_scc_dir/cert.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/cert.cer" "$_scc_dir/fullchain.cer" "$_scc_dir/ca.cer"
  _assertText "1" "$?"  ||  return
  _assertText "$_scc_ca" "$(cat "$_scc_dir/ca.cer")"  ||  return
  _assertText "$_scc_leaf
$_scc_ca" "$(cat "$_scc_dir/fullchain.cer")"  ||  return

  #the leaf only, e.g. a Merkle Tree Certificate from Let's Encrypt: the full
  #chain is the leaf, and the CA file of the earlier chain is emptied. Same
  #minimal config as le_test_pkcs_export_status: NetBSD openssl has no default one
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$_scc_dir/req.conf"
  openssl genrsa 2048 >"$_scc_dir/leaf.key" 2>/dev/null
  openssl req -new -x509 -sha256 -days 1 -key "$_scc_dir/leaf.key" -subj "/CN=leaf.example.com" -config "$_scc_dir/req.conf" -out "$_scc_dir/cert.cer" >/dev/null 2>&1
  _scc_real="$(cat "$_scc_dir/cert.cer")"
  #text next to the cert block is not copied
  printf "%s\n" "$_scc_real" EXTRA-TEXT >"$_scc_dir/mixed.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/mixed.cer" "$_scc_dir/mixed-full.cer" "$_scc_dir/mixed-ca.cer"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/mixed.cer")"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/mixed-full.cer")"  ||  return
  #a cut cert marker next to the cert block: it fails and the files stay
  printf "%s\n" "$_scc_real" "-----BEGIN CERT" >"$_scc_dir/tail.cer"
  printf "%s\n" old >"$_scc_dir/tail-full.cer"
  printf "%s\n" old >"$_scc_dir/tail-ca.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/tail.cer" "$_scc_dir/tail-full.cer" "$_scc_dir/tail-ca.cer"
  _assertText "1" "$?"  ||  return
  _assertText "old" "$(cat "$_scc_dir/tail-full.cer")"  ||  return
  _assertText "old" "$(cat "$_scc_dir/tail-ca.cer")"  ||  return
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/cert.cer" "$_scc_dir/fullchain.cer" "$_scc_dir/ca.cer"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/cert.cer")"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/fullchain.cer")"  ||  return
  _assertText "empty" "$(test -f "$_scc_dir/ca.cer" && test ! -s "$_scc_dir/ca.cer" && echo empty)"  ||  return

  #the CA or full chain file is the cert file itself (a domain named "ca" or
  #"fullchain", or a link; here another spelling of the path): the cert stays
  printf "%s\n" "$_scc_real" >"$_scc_dir/ca.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/ca.cer" "$_scc_dir/fullchain2.cer" "$_scc_dir/./ca.cer"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/ca.cer")"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/fullchain2.cer")"  ||  return
  printf "%s\n" "$_scc_real" >"$_scc_dir/fullchain.cer"
  printf "%s\n" stale >"$_scc_dir/ca2.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/fullchain.cer" "$_scc_dir/./fullchain.cer" "$_scc_dir/ca2.cer"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/fullchain.cer")"  ||  return
  _assertText "empty" "$(test -f "$_scc_dir/ca2.cer" && test ! -s "$_scc_dir/ca2.cer" && echo empty)"  ||  return

  #the CA and full chain files are one file: it keeps the full chain
  printf "%s\n" "$_scc_real" >"$_scc_dir/leaf.cer"
  printf "%s\n" old >"$_scc_dir/bundle.cer"
  "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/leaf.cer" "$_scc_dir/bundle.cer" "$_scc_dir/./bundle.cer"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/bundle.cer")"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/leaf.cer")"  ||  return

  #a CA file that cannot be written fails before the full chain changes
  mkdir "$_scc_dir/ca-dir"
  printf "%s\n" old >"$_scc_dir/full3.cer"
  if "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/leaf.cer" "$_scc_dir/full3.cer" "$_scc_dir/ca-dir" 2>/dev/null; then
    __fail "_split_cert_chain succeeded with a directory as the CA file."
    return 1
  fi
  _assertText "old" "$(cat "$_scc_dir/full3.cer")"  ||  return
  _assertText "$_scc_real" "$(cat "$_scc_dir/leaf.cer")"  ||  return
  #and so does a chain, whose CA file is written last
  printf "%s\n%s\n" "$_scc_leaf" "$_scc_ca" >"$_scc_dir/chain4.cer"
  if "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/chain4.cer" "$_scc_dir/full4.cer" "$_scc_dir/ca-dir" 2>/dev/null; then
    __fail "_split_cert_chain succeeded with a directory as the CA file of a chain."
    return 1
  fi

  #a full chain file that cannot be written fails, and a cert that is also
  #the CA file is written back
  printf "%s\n" "$_scc_real" >"$_scc_dir/ca.cer"
  if "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/ca.cer" "$_scc_dir/ca-dir" "$_scc_dir/./ca.cer" 2>/dev/null; then
    __fail "_split_cert_chain succeeded with a directory as the full chain file."
    return 1
  fi
  _assertText "$_scc_real" "$(cat "$_scc_dir/ca.cer")"  ||  return
  #and so does a chain
  printf "%s\n%s\n" "$_scc_leaf" "$_scc_ca" >"$_scc_dir/chain.cer"
  printf "%s\n" old >"$_scc_dir/ca3.cer"
  if "$lehome/$PROJECT_ENTRY" _split_cert_chain "$_scc_dir/chain.cer" "$_scc_dir/ca-dir" "$_scc_dir/ca3.cer" 2>/dev/null; then
    __fail "_split_cert_chain succeeded with a directory as the full chain file of a chain."
    return 1
  fi
  _assertText "$(printf "%s\n%s\n" "$_scc_leaf" "$_scc_ca")" "$(cat "$_scc_dir/chain.cer")"  ||  return
  _assertText "old" "$(cat "$_scc_dir/ca3.cer")"  ||  return
}

#The folder of a wildcard domain is named "*.example.com_ecc": the path must not
#be expanded to the folders of the other example.com domains (issue 7551).
#The skip guard looks for a line of the fix that _sh_issue_cert_download tests,
#and the guard there for one that is tested here: a lost quote is not a skip.
_sh_chain_wildcard_path() {
  if ! grep 'cat "[$]_relcert"' "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1; then
    _info "Skipped, this branch does not quote the path of a wildcard domain"
    return 0
  fi
  _cwp_dir="$(_kl_tmphome)"
  [ "$_cwp_dir" ] || { __fail "Cannot create a temp dir for the chain of a wildcard domain."; return 1; }
  #same minimal config as le_test_pkcs_export_status: NetBSD openssl has no default one
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$_cwp_dir/req.conf"
  openssl genrsa 2048 >"$_cwp_dir/test.key" 2>/dev/null
  for _cwp_n in leaf root other; do
    openssl req -new -x509 -sha256 -days 1 -key "$_cwp_dir/test.key" -subj "/CN=test-$_cwp_n" -config "$_cwp_dir/req.conf" -out "$_cwp_dir/$_cwp_n.cer" >/dev/null 2>&1  ||  { __fail "Cannot create $_cwp_n.cer"; return 1; }
  done
  mkdir "$_cwp_dir/*.example.com_ecc" "$_cwp_dir/www.example.com_ecc"  ||  return
  _cwp_chain="$_cwp_dir/*.example.com_ecc/fullchain.cer"
  cat "$_cwp_dir/leaf.cer" "$_cwp_dir/root.cer" >"$_cwp_chain"
  cat "$_cwp_dir/other.cer" >"$_cwp_dir/www.example.com_ecc/fullchain.cer"  ||  return

  #openssl prints "CN=x" or "CN = x"
  _assertText "$(printf "%s\n" test-leaf test-root)" "$("$lehome/$PROJECT_ENTRY" _get_chain_issuers "$_cwp_chain" | tr -d ' ')"  ||  return
  _assertText "$(printf "%s\n" test-leaf test-root)" "$("$lehome/$PROJECT_ENTRY" _get_chain_subjects "$_cwp_chain" | tr -d ' ')"  ||  return
  "$lehome/$PROJECT_ENTRY" _match_issuer "$_cwp_chain" "Test-Root" >/dev/null
  _assertText "0" "$?"  ||  return
  "$lehome/$PROJECT_ENTRY" _match_issuer "$_cwp_chain" "test-other" >/dev/null
  _assertText "1" "$?"  ||  return

  #the key of a wildcard domain signs a revocation: one key file, no others.
  #acme.sh runs as a program of its own and openssl is a script, because ksh93
  #(Solaris, illumos) does not take a function that a subshell replaces
  _cwp_key="$_cwp_dir/*.example.com_ecc/*.example.com.key"
  _cwp_ossl="sh ./openssl.sh"
  printf "%s\n" 'if [ "$1" = "dgst" ]; then' \
    '  echo "$*" >dgst.args' \
    '  [ -z "$_CWP_FAIL" ] || exit 1' \
    'fi' \
    'exec openssl "$@"' >"$_cwp_dir/openssl.sh"  ||  return
  #[fail]: prints the arguments of the sign command, then "signed" or the
  #error message. _calcjwk sets __ECC_KEY_LEN in a real run
  _cwp_sign() {
    printf "" >"$_cwp_dir/dgst.args"
    _cwp_rc=0
    (
      cd "$_cwp_dir"  ||  exit
      echo data | _CWP_FAIL="$1" __ECC_KEY_LEN=384 ACME_OPENSSL_BIN="$_cwp_ossl" LOG_FILE="" SYS_LOG="" NO_TIMESTAMP=1 ACME_FORCE_COLOR="" ACME_NO_COLOR=1 \
        "$lehome/$PROJECT_ENTRY" _sign "$_cwp_key" sha256 >sign.out 2>sign.err
    )  ||  _cwp_rc="$?"
    cat "$_cwp_dir/dgst.args"
    [ -z "$(cat "$_cwp_dir/sign.out")" ] || echo "signed $_cwp_rc"
    [ -z "$1" ] || echo "failed $_cwp_rc: $(sed -n '/^Sign failed/p' "$_cwp_dir/sign.err")"
  }
  for _cwp_n in RSA EC; do
    if [ "$_cwp_n" = "RSA" ]; then
      cat "$_cwp_dir/test.key" >"$_cwp_key"  ||  return
      _cwp_args="dgst -sign $_cwp_key -sha256"
    else
      openssl ecparam -name secp384r1 -genkey -noout >"$_cwp_key" 2>/dev/null  ||  return
      _cwp_args="dgst -sign $_cwp_key -sha384"
    fi
    cat "$_cwp_key" >"$_cwp_dir/www.example.com_ecc/www.example.com.key"  ||  return
    _assertText "$_cwp_args
signed 0" "$(_cwp_sign)"  ||  return
  done
  #an EC key that cannot sign: the error names the command and the key
  _assertText "$_cwp_args
failed 1: Sign failed: $_cwp_ossl dgst -sign $_cwp_key" "$(_cwp_sign fail)"  ||  return

  #nor is it split at a space, e.g. of --cert-home
  mkdir "$_cwp_dir/cert home" "$_cwp_dir/conf"  ||  return
  cat "$_cwp_chain" >"$_cwp_dir/cert home/fullchain.cer"
  "$lehome/$PROJECT_ENTRY" _match_issuer "$_cwp_dir/cert home/fullchain.cer" "test-root" >/dev/null
  _assertText "0" "$?"  ||  return
  #the messages name the whole path
  _cwp_home="$_cwp_dir/cert home/test.example.com_ecc"
  ACME_FORCE_COLOR="" ACME_NO_COLOR=1 "$lehome/$PROJECT_ENTRY" --create-domain-key -d test.example.com -k ec-384 --config-home "$_cwp_dir/conf" --cert-home "$_cwp_dir/cert home" >"$_cwp_dir/key.out" 2>&1
  _assertText "$_cwp_home/test.example.com.key" "$(sed -n 's/.*The domain key is here: //p' "$_cwp_dir/key.out")"  ||  return
  ACME_FORCE_COLOR="" ACME_NO_COLOR=1 "$lehome/$PROJECT_ENTRY" --remove -d test.example.com --ecc --config-home "$_cwp_dir/conf" --cert-home "$_cwp_dir/cert home" >"$_cwp_dir/remove.out" 2>&1
  _assertText "$_cwp_home" "$(sed -n 's/.*cert files are in //p' "$_cwp_dir/remove.out")"  ||  return
}

#issue() keeps the earlier cert files when the cert downloaded from the CA is
#incomplete, fails when the cert files cannot be saved, takes a leaf-only
#cert, and skips an incomplete alternate chain. The CA is stubbed: the order
#is resumed at finalize.
_sh_issue_cert_download() {
  _icd_dir="$(_kl_tmphome)"
  [ "$_icd_dir" ] || { __fail "Cannot create a temp dir for issue."; return 1; }
  #same minimal config as le_test_pkcs_export_status: NetBSD openssl has no default one
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$_icd_dir/req.conf"
  for _icd_n in leaf ca ca2; do
    openssl genrsa 2048 >"$_icd_dir/$_icd_n.key" 2>/dev/null
    openssl req -new -x509 -sha256 -days 1 -key "$_icd_dir/$_icd_n.key" -subj "/CN=$_icd_n.example.com" -config "$_icd_dir/req.conf" -out "$_icd_dir/$_icd_n.cer" >/dev/null 2>&1  ||  { __fail "Cannot create $_icd_n.cer"; return 1; }
  done
  _icd_leaf="$(cat "$_icd_dir/leaf.cer")"
  _icd_ca="$(cat "$_icd_dir/ca.cer")"
  _icd_ca2="$(cat "$_icd_dir/ca2.cer")"
  mkdir "$_icd_dir/ca-dir"

  set -- :
  . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
  LE_WORKING_DIR="$_icd_dir"
  LE_CONFIG_HOME="$_icd_dir"
  CERT_HOME="$_icd_dir"
  NO_ARI=1
  #sign the existing CSR: no key is made
  CSR_PATH="$_icd_dir/req.conf"
  CERT_KEY_PATH="$_icd_dir/none.key"
  CERT_PATH="$_icd_dir/cert.cer"
  CERT_FULLCHAIN_PATH="$_icd_dir/fullchain.cer"
  _initAPI() { :; }
  _on_before_issue() { :; }
  _regAccount() { :; }
  _readcaconf() { :; }
  _savedomainconf() { :; }
  _cleardomainconf() { :; }
  _readdomainconf() { :; }
  _saveaccountconf() { :; }
  _clearaccountconf() { :; }
  _clearup() { :; }
  _getfile() { echo AA; }
  _enddate() { :; }
  _ssldate2time() { :; }
  _on_issue_err() { _icd_seen="${_icd_seen}error,"; }
  _on_issue_success() { _icd_seen="${_icd_seen}success,"; }
  _match_issuer() {
    _icd_seen="${_icd_seen}match,"
    [ "$1" = "$CERT_FULLCHAIN_PATH.alt" ]
  }
  _send_signed_request() {
    _icd_seen="$_icd_seen$1,"
    code=200
    responseHeaders=""
    case "$1" in
    final) response='{"status":"valid","certificate":"cert"}' ;;
    cert)
      response="$_icd_primary"
      responseHeaders="$_icd_headers"
      ;;
    alt1) response="$_icd_leaf
$BEGIN_CERT
MIIBca" ;;
    alt2) response="$_icd_leaf
$_icd_ca2" ;;
    alt3) response="text $BEGIN_CERT" ;;
    alt4) response="$BEGIN_CERT
MIIBleaf
$END_CERT" ;;
    alt6) response="$BEGIN_CERT
MIIBleaf
$END_CERT
$_icd_ca2" ;;
    alt5)
      responseHeaders="HTTP/1.1 206 Partial Content"
      response="$_icd_leaf
$_icd_ca2"
      ;;
    *) return 1 ;;
    esac
  }
  #primary response, its headers, preferred chain, CA file[, cert file]:
  #prints the calls to the CA and to the hooks, then the status of issue
  _icd_issue() {
    (
      _icd_primary="$1"
      _icd_headers="$2"
      CA_CERT_PATH="$4"
      [ -z "$5" ] || CERT_PATH="$5"
      _ACME_IS_RENEW=1
      Le_Vlist='leaf.example.com#verified_ok#auth#http-01#no#auth'
      Le_OrderFinalize=final
      _icd_seen=""
      issue no leaf.example.com no 2048 "" "" "" "" "" "" "" "" "" "" "$3" >"$_icd_dir/issue.out" 2>&1
      _icd_rc="$?"
      echo "$_icd_seen$_icd_rc"
    )
  }
  _icd_old() {
    for _icd_f in cert.cer fullchain.cer ca.cer; do
      printf "%s\n" old >"$_icd_dir/$_icd_f"
    done
  }

  #a valid leaf and a block that is not closed, a BEGIN line cut short or
  #malformed, no complete block, or a cert file that cannot be written: issue
  #fails and the earlier cert, full chain and CA files stay
  _icd_sp="$BEGIN_CERT "
  for _icd_bad in "$_icd_leaf
$BEGIN_CERT
MIIBca" "$_icd_leaf
${BEGIN_CERT%-}" "$_icd_leaf
$_icd_sp
MIIBca
$END_CERT" "text $BEGIN_CERT" "write" "206" "400"; do
    _icd_old
    if [ "$_icd_bad" = "write" ]; then
      _assertText "final,cert,error,1" "$(_icd_issue "$_icd_leaf" "" "" "$_icd_dir/ca.cer" "$_icd_dir/ca-dir")"  ||  return
    elif [ "$_icd_bad" = "206" ] || [ "$_icd_bad" = "400" ]; then
      #a partial response (HTTP 206) that ends after the first cert, or an
      #error status with a cert in the body
      _assertText "final,cert,error,1" "$(_icd_issue "$_icd_leaf" "HTTP/1.1 $_icd_bad Status" "" "$_icd_dir/ca.cer")"  ||  return
    else
      _assertText "final,cert,error,1" "$(_icd_issue "$_icd_bad" "" "" "$_icd_dir/ca.cer")"  ||  return
    fi
    for _icd_f in cert.cer fullchain.cer ca.cer; do
      _assertText "old" "$(cat "$_icd_dir/$_icd_f")"  ||  return
    done
  done

  #the leaf alone (e.g. a Merkle Tree Certificate): the full chain is the
  #leaf, the CA file is empty, no intermediate CA message
  _icd_old
  _assertText "final,cert,success,0" "$(_icd_issue "$_icd_leaf" "" "" "$_icd_dir/ca.cer")"  ||  return
  _assertText "$_icd_leaf" "$(cat "$_icd_dir/cert.cer")"  ||  return
  _assertText "$_icd_leaf" "$(cat "$_icd_dir/fullchain.cer")"  ||  return
  _assertText "empty" "$(test -f "$_icd_dir/ca.cer" && test ! -s "$_icd_dir/ca.cer" && echo empty)"  ||  return
  _assertText "0" "$(grep -c "The intermediate CA cert is in" "$_icd_dir/issue.out")"  ||  return

  #the leaf alone or a chain, and a full chain or CA file that cannot be
  #written: issue fails before the earlier cert files change
  for _icd_chain in "$_icd_leaf" "$_icd_leaf
$_icd_ca"; do
    _icd_old
    _assertText "final,cert,error,1" "$(CERT_FULLCHAIN_PATH="$_icd_dir/ca-dir"; _icd_issue "$_icd_chain" "" "" "$_icd_dir/ca.cer")"  ||  return
    _assertText "final,cert,error,1" "$(_icd_issue "$_icd_chain" "" "" "$_icd_dir/ca-dir")"  ||  return
    #a full chain file in a directory that does not exist
    _assertText "final,cert,error,1" "$(CERT_FULLCHAIN_PATH="$_icd_dir/missing/fullchain.cer"; _icd_issue "$_icd_chain" "" "" "$_icd_dir/ca.cer")"  ||  return
    for _icd_f in cert.cer fullchain.cer ca.cer; do
      _assertText "old" "$(cat "$_icd_dir/$_icd_f")"  ||  return
    done
  done
  #a cert block that openssl cannot read fails before the earlier cert
  #files change
  _icd_old
  _assertText "final,cert,error,1" "$(_icd_issue "$BEGIN_CERT
MIIBca
$END_CERT" "" "" "$_icd_dir/ca.cer")"  ||  return
  _assertText "1" "$(grep -c "cannot be read" "$_icd_dir/issue.out")"  ||  return
  for _icd_f in cert.cer fullchain.cer ca.cer; do
    _assertText "old" "$(cat "$_icd_dir/$_icd_f")"  ||  return
  done
  #and so does a chain whose leaf openssl cannot read (openssl 3 would take
  #the CA cert after it)
  _assertText "final,cert,error,1" "$(_icd_issue "$BEGIN_CERT
MIIBca
$END_CERT
$_icd_ca" "" "" "$_icd_dir/ca.cer")"  ||  return
  for _icd_f in cert.cer fullchain.cer ca.cer; do
    _assertText "old" "$(cat "$_icd_dir/$_icd_f")"  ||  return
  done

  #a chain whose issuer is not the preferred one: the incomplete alternates
  #are skipped without an issuer check, the complete one is taken
  _icd_old
  _assertText "final,cert,match,alt1,alt3,alt2,match,success,0" "$(_icd_issue "$_icd_leaf
$_icd_ca" 'Link: <alt1>;rel="alternate"
Link: <alt3>;rel="alternate"
Link: <alt2>;rel="alternate"' "Test Root" "$_icd_dir/ca.cer")"  ||  return
  _assertText "$_icd_leaf" "$(cat "$_icd_dir/cert.cer")"  ||  return
  _assertText "$_icd_ca2" "$(cat "$_icd_dir/ca.cer")"  ||  return
  _assertText "1" "$(grep -c "The intermediate CA cert is in" "$_icd_dir/issue.out")"  ||  return
  _assertText "none" "$(test -e "$_icd_dir/cert.cer.alt" || test -e "$_icd_dir/fullchain.cer.alt" || test -e "$_icd_dir/ca.cer.alt" || echo none)"  ||  return

  #an alternate whose files cannot be saved is skipped: the primary chain stays
  _icd_old
  mkdir "$_icd_dir/ca5.cer.alt"
  _assertText "final,cert,match,alt2,success,0" "$(_icd_issue "$_icd_leaf
$_icd_ca" 'Link: <alt2>;rel="alternate"' "Test Root" "$_icd_dir/ca5.cer")"  ||  return
  _assertText "$_icd_ca" "$(cat "$_icd_dir/ca5.cer")"  ||  return
  _assertText "none" "$(test -e "$_icd_dir/cert.cer.alt" || test -e "$_icd_dir/fullchain.cer.alt" || echo none)"  ||  return

  #an alternate cert that does not parse is skipped without an issuer check,
  #and .alt files left by an earlier attempt are not taken
  _icd_old
  printf "%s\n" "$_icd_leaf" "$_icd_ca2" >"$_icd_dir/fullchain.cer.alt"
  printf "%s\n" "$_icd_ca2" >"$_icd_dir/ca.cer.alt"
  _assertText "final,cert,match,alt4,success,0" "$(_icd_issue "$_icd_leaf" 'Link: <alt4>;rel="alternate"' "Test Root" "$_icd_dir/ca.cer")"  ||  return
  _assertText "$_icd_leaf" "$(cat "$_icd_dir/cert.cer")"  ||  return
  _assertText "none" "$(test -e "$_icd_dir/cert.cer.alt" || test -e "$_icd_dir/fullchain.cer.alt" || test -e "$_icd_dir/ca.cer.alt" || echo none)"  ||  return
  #and so is a chain whose leaf does not parse (the split reads no leaf of a
  #chain, and its CA cert would match the issuer): the .alt files left by an
  #earlier attempt are removed, and the next alternate is still tried
  _icd_old
  for _icd_f in cert.cer fullchain.cer ca.cer; do
    printf "%s\n" stale >"$_icd_dir/$_icd_f.alt"
  done
  _assertText "final,cert,match,alt6,success,0" "$(_icd_issue "$_icd_leaf" 'Link: <alt6>;rel="alternate"' "Test Root" "$_icd_dir/ca.cer")"  ||  return
  _assertText "$_icd_leaf" "$(cat "$_icd_dir/cert.cer")"  ||  return
  _assertText "1" "$(grep -c "cannot be read" "$_icd_dir/issue.out")"  ||  return
  _assertText "none" "$(test -e "$_icd_dir/cert.cer.alt" || test -e "$_icd_dir/fullchain.cer.alt" || test -e "$_icd_dir/ca.cer.alt" || echo none)"  ||  return
  _icd_old
  _assertText "final,cert,match,alt6,alt2,match,success,0" "$(_icd_issue "$_icd_leaf" 'Link: <alt6>;rel="alternate"
Link: <alt2>;rel="alternate"' "Test Root" "$_icd_dir/ca.cer")"  ||  return
  _assertText "$_icd_ca2" "$(cat "$_icd_dir/ca.cer")"  ||  return

  #a partial alternate download (HTTP 206) is skipped: the primary chain stays
  _icd_old
  _assertText "final,cert,match,alt5,success,0" "$(_icd_issue "$_icd_leaf
$_icd_ca" 'Link: <alt5>;rel="alternate"' "Test Root" "$_icd_dir/ca.cer")"  ||  return
  _assertText "$_icd_ca" "$(cat "$_icd_dir/ca.cer")"  ||  return

  #the folder of a wildcard domain: .alt files left in the folder of another
  #domain are not taken into the alternate chain
  if grep 'certfile "[$]_cfile"' "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1; then
    mkdir "$_icd_dir/*.w" "$_icd_dir/www.w"  ||  return
    for _icd_f in www.w.cer fullchain.cer ca.cer; do
      printf "%s\n" stale >"$_icd_dir/www.w/$_icd_f.alt"  ||  return
    done
    _assertText "final,cert,match,alt2,match,success,0" "$(CERT_FULLCHAIN_PATH="$_icd_dir/*.w/fullchain.cer"; _icd_issue "$_icd_leaf
$_icd_ca" 'Link: <alt2>;rel="alternate"' "Test Root" "$_icd_dir/*.w/ca.cer" "$_icd_dir/*.w/*.w.cer")"  ||  return
    _assertText "$_icd_leaf" "$(cat "$_icd_dir/*.w/*.w.cer")"  ||  return
    _assertText "$_icd_ca2" "$(cat "$_icd_dir/*.w/ca.cer")"  ||  return
    _assertText "$_icd_leaf
$_icd_ca2" "$(cat "$_icd_dir/*.w/fullchain.cer")"  ||  return
  else
    _info "Skipped, this branch does not quote the path of a wildcard domain"
  fi
}

#--always-force-new-domain-key: the pre-generated key signs the CSR, but it
#replaces the domain key, and the next key is pre-generated, only when the new
#cert is saved. A failed renewal keeps the domain key, the next key and their
#saved lengths. The staged key of a key length change is swapped the same way.
_sh_issue_next_key() {
  if [ "$NO_ECC_CASES" ] || [ "$NO_ECC_384" ]; then
    _info "Skipped by NO_ECC_CASES or NO_ECC_384"
    return 0
  fi
  _ink_dir="$(_kl_tmphome)"
  [ "$_ink_dir" ] || { __fail "Cannot create a temp dir for issue."; return 1; }
  #same minimal config as le_test_pkcs_export_status: NetBSD openssl has no default one
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$_ink_dir/req.conf"
  openssl genrsa 2048 >"$_ink_dir/ca-src.key" 2>/dev/null
  openssl req -new -x509 -sha256 -days 1 -key "$_ink_dir/ca-src.key" -subj "/CN=ca.example.com" -config "$_ink_dir/req.conf" -out "$_ink_dir/ca-src.cer" >/dev/null 2>&1  ||  { __fail "Cannot create ca-src.cer"; return 1; }

  set -- :
  . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
  LE_WORKING_DIR="$_ink_dir"
  LE_CONFIG_HOME="$_ink_dir"
  CERT_HOME="$_ink_dir"
  NO_ARI=1
  #a saved next renewal time must not skip the second renewal
  FORCE=1
  DOMAIN_CONF="$_ink_dir/d.conf"
  CERT_KEY_PATH="$_ink_dir/d.key"
  CSR_PATH="$_ink_dir/d.csr"
  CERT_PATH="$_ink_dir/d.cer"
  CERT_FULLCHAIN_PATH="$_ink_dir/fullchain.cer"
  CA_CERT_PATH="$_ink_dir/ca.cer"
  DOMAIN_BACKUP_PATH="$_ink_dir/backup"
  for _ink_n in active next; do
    _createkey ec-256 "$_ink_dir/$_ink_n.saved" >/dev/null 2>&1  ||  { __fail "Cannot create $_ink_n.saved"; return 1; }
  done
  _initAPI() { :; }
  _on_before_issue() { :; }
  _regAccount() { :; }
  _readcaconf() { :; }
  _saveaccountconf() { :; }
  _clearaccountconf() { :; }
  _clearup() { :; }
  _getfile() { echo AA; }
  _enddate() { :; }
  _ssldate2time() { :; }
  _initpath() { :; }
  _on_issue_err() { _ink_seen="${_ink_seen}error,"; }
  _on_issue_success() { _ink_seen="${_ink_seen}success,"; }
  #records the key of the CSR and makes the CSR file, as _createcsr does
  _createcsr() {
    _ink_seen="${_ink_seen}csr:${3##*/},"
    _ink_csr_key="$3"
    printf "%s\n" csr >"$4"
  }
  #a chain whose leaf is for the given key
  _ink_chain_for() {
    openssl req -new -x509 -sha256 -days 1 -key "$1" -subj "/CN=d.example.com" -config "$_ink_dir/req.conf" 2>/dev/null
    cat "$_ink_dir/ca-src.cer"
  }
  #_ink_cert: "down" (finalize fails), "auto" (a chain for the key of the
  #CSR), or the cert response; _ink_empty_next empties the next key file
  #while the cert is downloaded
  _send_signed_request() {
    _ink_seen="$_ink_seen$1,"
    code=200
    responseHeaders=""
    case "$1" in
    final)
      [ "$_ink_cert" != "down" ] || return 1
      response='{"status":"valid","certificate":"cert"}'
      ;;
    cert)
      [ -z "$_ink_empty_next" ] || printf "" >"$CERT_KEY_PATH.next"
      if [ "$_ink_cert" = "auto" ]; then
        response="$(_ink_chain_for "$_ink_csr_key")"
      else
        response="$_ink_cert"
      fi
      ;;
    *) return 1 ;;
    esac
  }
  #an ec-256 domain key and next key renewed to ec-384 (ec-256 is deprecated):
  #the pre-generated ec-256 key is used, the next one is ec-384
  _ink_reset() {
    cat "$_ink_dir/active.saved" >"$CERT_KEY_PATH"
    chmod 600 "$CERT_KEY_PATH"
    cat "$_ink_dir/next.saved" >"$CERT_KEY_PATH.next"
    printf "Le_Keylength='ec-256'\nLe_NextKeylength='ec-256'\n" >"$DOMAIN_CONF"
    rm -f "$DOMAIN_BACKUP_PATH/key.ec-256.bak"
  }
  #cert response: prints the key of the CSR, the calls to the CA and to the
  #hooks, then the status of issue
  _ink_issue() {
    (
      _ink_cert="$1"
      _ACME_IS_RENEW="$_ink_renew"
      Le_ForceNewDomainKey="$_ink_force"
      Le_Vlist='d.example.com#verified_ok#auth#http-01#no#auth'
      Le_OrderFinalize=final
      _ink_seen=""
      issue no d.example.com no "$_ink_len" >"$_ink_dir/issue.out" 2>&1
      _ink_rc="$?"
      echo "$_ink_seen$_ink_rc"
    )
  }
  _ink_lens() {
    printf "%s,%s\n" "$(_readdomainconf Le_Keylength)" "$(_readdomainconf Le_NextKeylength)"
  }
  #prints "paired" when the cert is for the domain key
  _ink_paired() {
    _ink_cpub="$(openssl x509 -in "$CERT_PATH" -pubkey -noout 2>/dev/null)"
    if [ -n "$_ink_cpub" ] && [ "$_ink_cpub" = "$(openssl pkey -in "$CERT_KEY_PATH" -pubout 2>/dev/null)" ]; then
      echo paired
    fi
  }
  _ink_curve() {
    case "$(openssl ec -in "$1" -noout -text 2>/dev/null)" in
    *secp384r1*) echo secp384r1 ;;
    *prime256v1*) echo prime256v1 ;;
    *) echo other ;;
    esac
  }
  _ink_none() {
    test -e "$1" || echo none
  }

  _ink_force=1
  _ink_renew=1
  _ink_len=ec-384
  _ink_empty_next=""
  #the CA is down, or the cert download is incomplete: the pre-generated key
  #signed the CSR, but the domain key, the next key and the lengths stay
  for _ink_bad in down "$BEGIN_CERT
MIIBca"; do
    _ink_reset
    _ink_want="csr:d.key.next,final,cert,error,1"
    [ "$_ink_bad" != "down" ] || _ink_want="csr:d.key.next,final,error,1"
    _assertText "$_ink_want" "$(_ink_issue "$_ink_bad")"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH.next")"  ||  return
    _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  done
  #the full chain or CA file cannot be written, or the cert cannot be read:
  #issue fails before the cert changes, so the earlier cert and the domain
  #key stay a pair, and the next key and the lengths stay
  _ink_reset
  _ink_chain_for "$CERT_KEY_PATH" >"$CERT_PATH"
  for _ink_out in fullchain ca missing unreadable; do
    (
      _ink_resp=auto
      if [ "$_ink_out" = "fullchain" ]; then
        CERT_FULLCHAIN_PATH="$_ink_dir"
      elif [ "$_ink_out" = "ca" ]; then
        CA_CERT_PATH="$_ink_dir"
      elif [ "$_ink_out" = "missing" ]; then
        CA_CERT_PATH="$_ink_dir/missing/ca.cer"
      else
        _ink_resp="$BEGIN_CERT
MIIBca
$END_CERT"
      fi
      _ink_issue "$_ink_resp" >"$_ink_dir/result.txt"
    )
    _assertText "csr:d.key.next,final,cert,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
    _assertText "paired" "$(_ink_paired)"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH.next")"  ||  return
    _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  done

  #the new cert is saved: the pre-generated key replaces the domain key, and a
  #new ec-384 key is pre-generated
  _ink_reset
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "secp384r1" "$(_ink_curve "$CERT_KEY_PATH.next")"  ||  return
  _assertText "ec-256,ec-384" "$(_ink_lens)"  ||  return
  _assertText "none" "$(_ink_none "$CERT_KEY_PATH.new")"  ||  return
  #an ec-256 key replaced by an ec-256 key is not backed up
  _assertText "none" "$(_ink_none "$DOMAIN_BACKUP_PATH/key.ec-256.bak")"  ||  return
  #the next renewal uses that ec-384 key, the ec-256 key it replaces is backed up
  cat "$CERT_KEY_PATH.next" >"$_ink_dir/next2.saved"
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next2.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$DOMAIN_BACKUP_PATH/key.ec-256.bak")"  ||  return
  _assertText "changed" "$(_kl_same "$_ink_dir/next2.saved" "$CERT_KEY_PATH.next")"  ||  return
  _assertText "secp384r1" "$(_ink_curve "$CERT_KEY_PATH.next")"  ||  return
  _assertText "ec-384,ec-384" "$(_ink_lens)"  ||  return
  #an ec-384 key replaced by an ec-384 key is not backed up, the ec-256
  #backup stays
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "none" "$(_ink_none "$DOMAIN_BACKUP_PATH/key.ec-384.bak")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$DOMAIN_BACKUP_PATH/key.ec-256.bak")"  ||  return
  #a conf of an older version saved no next key length: the pre-generated key
  #has the domain key's length
  _ink_reset
  printf "Le_Keylength='ec-256'\n" >"$DOMAIN_CONF"
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "ec-256,ec-384" "$(_ink_lens)"  ||  return
  #the pre-generated key has another name of the same curve: not backed up
  _ink_reset
  printf "Le_Keylength='prime256v1'\nLe_NextKeylength='ec-256'\n" >"$DOMAIN_CONF"
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "none" "$(_ink_none "$DOMAIN_BACKUP_PATH/key.prime256v1.bak")"  ||  return

  #the next key cannot be pre-generated: the cert and its key are saved, and
  #the key in use is not left behind as the next key
  _ink_reset
  (
    _createkey() { return 1; }
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key.next,final,cert,success,0" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "none" "$(_ink_none "$CERT_KEY_PATH.next")"  ||  return
  _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return

  #the staged key cannot be read at the swap, or is emptied before it: issue
  #fails; the cert files are the new cert's, and its key stays in the next key
  #file unless that was emptied
  _ink_reset
  (
    cat() {
      if [ "$1" = "$CERT_KEY_PATH.next" ]; then
        return 1
      fi
      command cat "$@"
    }
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key.next,final,cert,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH.next")"  ||  return
  _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  _ink_reset
  _ink_empty_next=1
  _assertText "csr:d.key.next,final,cert,error,1" "$(_ink_issue "$(_ink_chain_for "$_ink_dir/next.saved")")"  ||  return
  _ink_empty_next=""
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return

  #the domain key path is a directory: issue fails before the order
  _ink_reset
  mkdir "$_ink_dir/key-dir"
  cat "$_ink_dir/next.saved" >"$_ink_dir/key-dir.next"
  printf "%s\n" x >"$_ink_dir/key-dir/x"
  (
    CERT_KEY_PATH="$_ink_dir/key-dir"
    CSR_PATH="$_ink_dir/key-dir.csr"
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _ink_dirres="$(cat "$_ink_dir/result.txt")"
  case "$_ink_dirres" in
  *final*) _ink_dirres="ordered: $_ink_dirres" ;;
  *error,1) _ink_dirres="refused" ;;
  esac
  _assertText "refused" "$_ink_dirres"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$_ink_dir/key-dir.next")"  ||  return

  #a missing domain key cannot be made from the pre-generated key: issue
  #fails before the CSR, and the next key stays
  _ink_reset
  mv "$CERT_KEY_PATH" "$_ink_dir/moved.key"
  (
    #no CSR either, else it would be signed as the user's own
    CSR_PATH="$_ink_dir/nokey.csr"
    cat() {
      if [ "$1" = "$CERT_KEY_PATH.next" ]; then
        return 1
      fi
      command cat "$@"
    }
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH.next")"  ||  return
  #the empty domain key file left then cannot be made private: issue fails
  #before the key is written into it
  (
    CSR_PATH="$_ink_dir/nokey.csr"
    chmod() { return 1; }
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "" "$(cat "$CERT_KEY_PATH")"  ||  return
  #with chmod working, that empty file is made private and gets the key
  chmod 644 "$CERT_KEY_PATH"
  (
    CSR_PATH="$_ink_dir/nokey.csr"
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key,final,cert,success,0" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH")"  ||  return
  printf "" >"$_ink_dir/perm-600.probe"
  chmod 600 "$_ink_dir/perm-600.probe"
  if [ "$(find "$_ink_dir/perm-600.probe" -perm 600 -print 2>/dev/null)" ]; then
    _assertText "$CERT_KEY_PATH" "$(find "$CERT_KEY_PATH" -perm 600 -print)"  ||  return
  fi

  #the domain key cannot be written (not for root): issue fails before the
  #order, and the keys stay
  printf "" >"$_ink_dir/perm-ro.probe"
  chmod 400 "$_ink_dir/perm-ro.probe"
  if [ ! -w "$_ink_dir/perm-ro.probe" ]; then
    _ink_reset
    chmod 400 "$CERT_KEY_PATH"
    _assertText "csr:d.key.next,error,1" "$(_ink_issue auto)"  ||  return
    chmod 600 "$CERT_KEY_PATH"
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH.next")"  ||  return
  fi

  #no domain key file (e.g. a restored domain dir): there is nothing to keep,
  #the pre-generated key is the domain key at once, made private whatever the
  #umask, and the next key is made again; a retry after a failure goes on
  #with them, not with the CSR as if it were the user's
  _ink_reset
  mv "$CERT_KEY_PATH" "$_ink_dir/moved.key"
  (
    CSR_PATH="$_ink_dir/restored.csr"
    umask 022
    _ink_issue down >"$_ink_dir/result.txt"
    cat "$CERT_KEY_PATH.next" >"$_ink_dir/next4.saved"
    _ink_issue auto >>"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key,final,error,1
csr:d.key.next,final,cert,success,0" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next4.saved" "$CERT_KEY_PATH")"  ||  return
  printf "" >"$_ink_dir/perm-rw.probe"
  chmod 600 "$_ink_dir/perm-rw.probe"
  if [ "$(find "$_ink_dir/perm-rw.probe" -perm 600 -print 2>/dev/null)" ]; then
    _assertText "$CERT_KEY_PATH" "$(find "$CERT_KEY_PATH" -perm 600 -print)"  ||  return
  fi

  #no usable pre-generated key (none, an empty file, the newline an older
  #version left, or a cut key): the renewal stages a new key and makes the
  #next key again, and a failed renewal keeps the domain key
  _ink_len=ec-256
  for _ink_next in none empty newline cut; do
    _ink_reset
    case "$_ink_next" in
    none) mv "$CERT_KEY_PATH.next" "$_ink_dir/moved.next" ;;
    empty) printf "" >"$CERT_KEY_PATH.next" ;;
    newline) echo "" >"$CERT_KEY_PATH.next" ;;
    cut) printf "%s\n" "-----BEGIN EC PRIVATE KEY-----" >"$CERT_KEY_PATH.next" ;;
    esac
    _assertText "csr:d.key.new,final,error,1 $_ink_next" "$(_ink_issue down) $_ink_next"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
    _assertText "prime256v1" "$(_ink_curve "$CERT_KEY_PATH.next")"  ||  return
    _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  done
  #the retry uses the next key made then
  cat "$CERT_KEY_PATH.next" >"$_ink_dir/next3.saved"
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/next3.saved" "$CERT_KEY_PATH")"  ||  return
  #no pre-generated key and a new key cannot be made: issue fails before the
  #CSR, and the domain key stays
  _ink_reset
  mv "$CERT_KEY_PATH.next" "$_ink_dir/moved.next"
  (
    _createkey() { return 1; }
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
  #the staged new key cannot be read at the swap: issue fails, and the new
  #cert's key stays in the staged file
  _ink_reset
  mv "$CERT_KEY_PATH.next" "$_ink_dir/moved.next"
  (
    cat() {
      if [ "$1" = "$CERT_KEY_PATH.new" ]; then
        return 1
      fi
      command cat "$@"
    }
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key.new,final,cert,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "prime256v1" "$(_ink_curve "$CERT_KEY_PATH.new")"  ||  return
  #no pre-generated key and the cert is saved: the staged key is the domain key
  _ink_reset
  mv "$CERT_KEY_PATH.next" "$_ink_dir/moved.next"
  _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "changed" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "none" "$(_ink_none "$CERT_KEY_PATH.new")"  ||  return
  _assertText "prime256v1" "$(_ink_curve "$CERT_KEY_PATH.next")"  ||  return
  _assertText "none" "$(_ink_none "$DOMAIN_BACKUP_PATH/key.ec-256.bak")"  ||  return

  #a new issue, not a renewal, uses a pre-generated key of its length
  _ink_renew=""
  _ink_reset
  _assertText "csr:d.key.next,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "changed" "$(_kl_same "$_ink_dir/next.saved" "$CERT_KEY_PATH.next")"  ||  return
  _assertText "prime256v1" "$(_ink_curve "$CERT_KEY_PATH.next")"  ||  return
  _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  _ink_renew=1

  #without --always-force-new-domain-key the renewal to ec-384 stages a new
  #key: it replaces the domain key when the new cert is saved
  _ink_force=""
  _ink_len=ec-384
  _ink_reset
  _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "paired" "$(_ink_paired)"  ||  return
  _assertText "secp384r1" "$(_ink_curve "$CERT_KEY_PATH")"  ||  return
  _assertText "none" "$(_ink_none "$CERT_KEY_PATH.new")"  ||  return
  _assertText "ec-384,ec-256" "$(_ink_lens)"  ||  return
  #the ec-256 key it replaces is backed up, private
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$DOMAIN_BACKUP_PATH/key.ec-256.bak")"  ||  return
  if [ "$(find "$_ink_dir/perm-rw.probe" -perm 600 -print 2>/dev/null)" ]; then
    _assertText "$DOMAIN_BACKUP_PATH/key.ec-256.bak" "$(find "$DOMAIN_BACKUP_PATH/key.ec-256.bak" -perm 600 -print)"  ||  return
  fi
  #a backup is kept, whatever it holds: a retry after a failed key swap or
  #conf save must not copy the key that is there now
  _ink_reset
  printf "%s\n" "saved-copy" >"$_ink_dir/sentinel.saved"
  cat "$_ink_dir/sentinel.saved" >"$DOMAIN_BACKUP_PATH/key.ec-256.bak"
  _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/sentinel.saved" "$DOMAIN_BACKUP_PATH/key.ec-256.bak")"  ||  return
  #the old key cannot be backed up: issue fails before the order, and the
  #domain key and the lengths stay
  _ink_reset
  printf "" >"$_ink_dir/notadir"
  (
    DOMAIN_BACKUP_PATH="$_ink_dir/notadir"
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key.new,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  #a step of the backup fails: the renewal fails and keeps the domain key,
  #a cut copy stays in the temp file, the retry makes the whole backup
  _ink_bak="$DOMAIN_BACKUP_PATH/key.ec-256.bak"
  for _ink_fail in touch chmod cat mv mvnoop mvnoopempty; do
    _ink_reset
    if [ "$_ink_fail" = mvnoopempty ]; then
      printf "" >"$_ink_bak"
    fi
    (
      #mvnoop: mv says yes but moves nothing, as a declined prompt does
      mv() {
        if [ "$_ink_fail" = mv ] && [ "$2" = "$_ink_bak" ]; then
          return 1
        fi
        if { [ "$_ink_fail" = mvnoop ] || [ "$_ink_fail" = mvnoopempty ]; } && [ "$2" = "$_ink_bak" ]; then
          return 0
        fi
        command mv "$@"
      }
      touch() {
        if [ "$_ink_fail" = touch ] && [ "$1" = "$_ink_bak.new" ]; then
          return 1
        fi
        command touch "$@"
      }
      chmod() {
        if [ "$_ink_fail" = chmod ] && [ "$2" = "$_ink_bak.new" ]; then
          return 1
        fi
        command chmod "$@"
      }
      cat() {
        if [ "$_ink_fail" = cat ] && [ "$1" = "$CERT_KEY_PATH" ]; then
          printf "%s\n" "-----BEGIN EC PRIVATE KEY-----"
          return 1
        fi
        command cat "$@"
      }
      _ink_issue auto >"$_ink_dir/result.txt"
    )
    _assertText "csr:d.key.new,error,1 $_ink_fail" "$(cat "$_ink_dir/result.txt") $_ink_fail"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
    _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
    if [ "$_ink_fail" = mvnoopempty ]; then
      _assertText "empty" "$([ -f "$_ink_bak" ] && [ ! -s "$_ink_bak" ] && echo empty)"  ||  return
    else
      _assertText "none" "$(_ink_none "$_ink_bak")"  ||  return
    fi
    _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$_ink_bak")"  ||  return
    _assertText "none" "$(_ink_none "$_ink_bak.new")"  ||  return
  done
  #an empty backup file is replaced
  _ink_reset
  printf "" >"$_ink_bak"
  _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$_ink_bak")"  ||  return
  #the backup is private before the key is written to it, also with umask
  #022: checked where chmod turns a file made with umask 022 into 600
  _ink_probe="$(
    umask 022
    printf "" >"$_ink_dir/perm022.probe"
    chmod 600 "$_ink_dir/perm022.probe"
    find "$_ink_dir/perm022.probe" -perm 600 -print 2>/dev/null
  )"
  if [ "$_ink_probe" ]; then
    _ink_reset
    printf "" >"$_ink_dir/mode.txt"
    (
      umask 022
      cat() {
        if [ "$1" = "$CERT_KEY_PATH" ]; then
          find "$_ink_bak.new" -perm 600 -print >"$_ink_dir/mode.txt"
        fi
        command cat "$@"
      }
      _ink_issue auto >"$_ink_dir/result.txt"
    )
    _assertText "csr:d.key.new,final,cert,success,0" "$(cat "$_ink_dir/result.txt")"  ||  return
    _assertText "$_ink_bak.new" "$(cat "$_ink_dir/mode.txt")"  ||  return
  fi
  #each name of the ec-256 curve is backed up under its own name
  for _ink_alias in prime256v1 secp256r1 P-256; do
    _ink_reset
    printf "Le_Keylength='%s'\n" "$_ink_alias" >"$DOMAIN_CONF"
    _assertText "csr:d.key.new,final,cert,success,0 $_ink_alias" "$(_ink_issue auto) $_ink_alias"  ||  return
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$DOMAIN_BACKUP_PATH/key.$_ink_alias.bak")"  ||  return
  done
  #the key swap is done but the new length is not saved: the retry keeps the
  #backup of the ec-256 key, not the ec-384 key that is there now
  _ink_reset
  _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  printf "Le_Keylength='ec-256'\nLe_NextKeylength='ec-256'\n" >"$DOMAIN_CONF"
  _assertText "secp384r1" "$(_ink_curve "$CERT_KEY_PATH")"  ||  return
  _assertText "csr:d.key.new,final,cert,success,0" "$(_ink_issue auto)"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$_ink_bak")"  ||  return
  #a new issue, not a renewal, from the ec-256 key to a pre-generated ec-384
  #key makes no backup
  _ink_reset
  _createkey ec-384 "$CERT_KEY_PATH.next" >/dev/null 2>&1
  printf "Le_Keylength='ec-256'\nLe_NextKeylength='ec-384'\n" >"$DOMAIN_CONF"
  (
    _ink_force=1
    _ink_renew=""
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key.next,final,cert,success,0" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "none" "$(_ink_none "$_ink_bak")"  ||  return
  #a directory at the backup path: mv moves the copy into it, issue fails
  #before the order and keeps the domain key
  _ink_reset
  (
    DOMAIN_BACKUP_PATH="$_ink_dir/backup-dir-case"
    mkdir -p "$DOMAIN_BACKUP_PATH/key.ec-256.bak"
    _ink_issue auto >"$_ink_dir/result.txt"
  )
  _assertText "csr:d.key.new,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
  _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
  _assertText "ec-256,ec-256" "$(_ink_lens)"  ||  return
  #a new order (no saved validation list): a backup that cannot be made
  #stops issue before newOrder, and the backup is there when newOrder is sent
  for _ink_order in nobackup backup; do
    _ink_reset
    printf "" >"$_ink_dir/notadir"
    (
      [ "$_ink_order" = backup ] || DOMAIN_BACKUP_PATH="$_ink_dir/notadir"
      _send_signed_request() {
        _ink_seen="$_ink_seen$1,"
        if [ "$1" = neworder ]; then
          _ink_seen="$_ink_seen$(_kl_same "$_ink_dir/active.saved" "$_ink_bak"),"
        fi
        return 1
      }
      _ACME_IS_RENEW=1
      Le_ForceNewDomainKey=""
      Le_Vlist=""
      ACME_NEW_ORDER=neworder
      _ink_seen=""
      issue no d.example.com no ec-384 >"$_ink_dir/issue.out" 2>&1
      _ink_rc="$?"
      echo "$_ink_seen$_ink_rc"
    ) >"$_ink_dir/result.txt"
    _assertText "same" "$(_kl_same "$_ink_dir/active.saved" "$CERT_KEY_PATH")"  ||  return
    if [ "$_ink_order" = backup ]; then
      _assertText "csr:d.key.new,neworder,same,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
    else
      _assertText "csr:d.key.new,error,1" "$(cat "$_ink_dir/result.txt")"  ||  return
    fi
  done
}

_sh_to_pkcs_ca_file() {
  _tpc_dir="$(_kl_tmphome)"
  [ "$_tpc_dir" ] || { __fail "Cannot create a temp dir for _toPkcs."; return 1; }
  #same minimal config as le_test_pkcs_export_status: NetBSD openssl has no default one
  printf "[ req_distinguished_name ]\n[ req ]\ndistinguished_name = req_distinguished_name\n" >"$_tpc_dir/req.conf"
  for _tpc_n in leaf ca; do
    openssl genrsa 2048 >"$_tpc_dir/$_tpc_n.key" 2>/dev/null
    openssl req -new -x509 -sha256 -days 1 -key "$_tpc_dir/$_tpc_n.key" -subj "/CN=$_tpc_n.example.com" -config "$_tpc_dir/req.conf" -out "$_tpc_dir/$_tpc_n.cer" >/dev/null 2>&1
  done
  : >"$_tpc_dir/empty.cer"

  #a leaf-only cert (e.g. a Merkle Tree Certificate) has an empty CA file: the
  #PFX holds the cert alone; a CA file adds its cert; a missing one fails. The
  #form without a password is in _sh_to_pkcs_args: openssl would prompt.
  _tpc_leafpub="$(openssl pkey -in "$_tpc_dir/leaf.key" -pubout)"  ||  { __fail "Cannot read the public key of leaf.key"; return 1; }
  [ "$_tpc_leafpub" ]  ||  { __fail "No public key in leaf.key"; return 1; }
  _tpc_i=0
  for _tpc_ca in empty.cer ca.cer missing.cer; do
    for _tpc_args in "pw" "pw name" "pw name caname"; do
      #a new output file each time, so an earlier PFX cannot stand in
      _tpc_i="$(_math "$_tpc_i" + 1)"
      _tpc_out="$_tpc_dir/out$_tpc_i.pfx"
      DOMAIN_CONF="$_tpc_dir/d.conf" "$lehome/$PROJECT_ENTRY" _toPkcs "$_tpc_out" "$_tpc_dir/leaf.key" "$_tpc_dir/leaf.cer" "$_tpc_dir/$_tpc_ca" $_tpc_args >/dev/null 2>&1
      _tpc_rc="$?"
      if [ "$_tpc_ca" = "missing.cer" ]; then
        _assertText "1" "$_tpc_rc"  ||  return
        continue
      fi
      _assertText "0" "$_tpc_rc"  ||  return
      _tpc_p12="$(openssl pkcs12 -in "$_tpc_out" -nokeys -passin pass:pw 2>/dev/null)"  ||  { __fail "Cannot read the PFX of $_tpc_ca $_tpc_args"; return 1; }
      _tpc_n=1
      [ "$_tpc_ca" = "ca.cer" ] && _tpc_n=2
      _assertText "$_tpc_n" "$(printf "%s\n" "$_tpc_p12" | grep -c "^$BEGIN_CERT")"  ||  return
      #the key in the PFX is the leaf's
      _tpc_key="$(openssl pkcs12 -in "$_tpc_out" -nocerts -nodes -passin pass:pw 2>/dev/null)"  ||  { __fail "Cannot read the key of the PFX of $_tpc_ca $_tpc_args"; return 1; }
      _tpc_pub="$(printf "%s\n" "$_tpc_key" | openssl pkey -pubout 2>/dev/null)"  ||  { __fail "Cannot read the public key of the PFX of $_tpc_ca $_tpc_args"; return 1; }
      _assertText "$_tpc_leafpub" "$_tpc_pub"  ||  return
    done
  done

  #an empty CA file next to a full chain that is not the cert alone (one with
  #a CA cert after an interrupted write, an empty or cut one, another cert, a
  #directory or a missing file) fails; next to the cert alone it does not
  cat "$_tpc_dir/leaf.cer" "$_tpc_dir/ca.cer" >"$_tpc_dir/fullchain.cer"
  printf "%s\n" "$BEGIN_CERT" >"$_tpc_dir/broken.cer"
  mkdir "$_tpc_dir/full-dir"
  for _tpc_full in fullchain.cer empty.cer broken.cer ca.cer full-dir absent.cer; do
    DOMAIN_CONF="$_tpc_dir/d.conf" CERT_FULLCHAIN_PATH="$_tpc_dir/$_tpc_full" "$lehome/$PROJECT_ENTRY" _toPkcs "$_tpc_dir/chain.pfx" "$_tpc_dir/leaf.key" "$_tpc_dir/leaf.cer" "$_tpc_dir/empty.cer" pw >/dev/null 2>&1
    _assertText "1" "$?"  ||  return
  done
  DOMAIN_CONF="$_tpc_dir/d.conf" CERT_FULLCHAIN_PATH="$_tpc_dir/leaf.cer" "$lehome/$PROJECT_ENTRY" _toPkcs "$_tpc_dir/leaf.pfx" "$_tpc_dir/leaf.key" "$_tpc_dir/leaf.cer" "$_tpc_dir/empty.cer" pw >/dev/null 2>&1
  _assertText "0" "$?"  ||  return
}

_sh_to_pkcs_args() {
  _tpa_dir="$(_kl_tmphome)"
  [ "$_tpa_dir" ] || { __fail "Cannot create a temp dir for _toPkcs."; return 1; }
  : >"$_tpa_dir/empty.cer"
  printf "%s\n" ca >"$_tpa_dir/ca.cer"
  set -- :
  . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
  _savedomainconf() { :; }
  _tpa_probe() { _tpa_seen="$*"; }
  ACME_OPENSSL_BIN=_tpa_probe
  _tpa_base="pkcs12 -export -out out -inkey key -in leaf"

  #the form without a password, which openssl would prompt for: -certfile for
  #a CA file that is missing or not empty; the caller's arguments are kept
  set -- left right
  _toPkcs out key leaf "$_tpa_dir/empty.cer"
  _assertText "$_tpa_base" "$_tpa_seen"  ||  return
  _toPkcs out key leaf "$_tpa_dir/ca.cer"
  _assertText "$_tpa_base -certfile $_tpa_dir/ca.cer" "$_tpa_seen"  ||  return
  _toPkcs out key leaf "$_tpa_dir/missing.cer"
  _assertText "$_tpa_base -certfile $_tpa_dir/missing.cer" "$_tpa_seen"  ||  return
  _assertText "2:left:right" "$#:$1:$2"  ||  return

  #the named forms keep their options after the CA file
  _toPkcs out key leaf "$_tpa_dir/empty.cer" pw name caname
  _assertText "$_tpa_base -password pass:pw -name name -caname caname" "$_tpa_seen"  ||  return
  _toPkcs out key leaf "$_tpa_dir/ca.cer" pw name
  _assertText "$_tpa_base -certfile $_tpa_dir/ca.cer -password pass:pw -name name" "$_tpa_seen"  ||  return
}

_sh_fortigate_empty_ca() {
  _fge_dir="$(_kl_tmphome)"
  [ "$_fge_dir" ] || { __fail "Cannot create a temp dir for fortigate."; return 1; }
  printf "%s\n" key >"$_fge_dir/key"
  printf "%s\n" "$BEGIN_CERT" leaf "$END_CERT" >"$_fge_dir/full"
  : >"$_fge_dir/empty.cer"
  printf "%s\n" ca >"$_fge_dir/ca.cer"
  mkdir "$_fge_dir/ca-dir"
  . "$lehome/deploy/fortigate.sh"  ||  { __fail "Cannot load deploy/fortigate.sh"; return 1; }
  _savedeployconf() { :; }
  _getdeployconf() { :; }
  _fortigate_deployer() { _fge_seen="${_fge_seen}import,"; }
  _fortigate_upload_ca_cert() { _fge_seen="${_fge_seen}ca,"; }
  _fortigate_set_active_web_cert() { _fge_seen="${_fge_seen}active"; }
  _fortigate_cleanup_previous_certificate() { :; }
  FGT_HOST=fw.example.com
  FGT_TOKEN=test

  #a leaf-only cert (e.g. a Merkle Tree Certificate) has an empty CA file: no
  #CA import, nor for a directory (its size is not 0 on most systems); a CA
  #file is imported before the activation
  for _fge_ca in empty.cer ca-dir ca.cer; do
    _fge_seen=""
    fortigate_deploy fw.example.com "$_fge_dir/key" "$_fge_dir/full" "$_fge_dir/$_fge_ca" "$_fge_dir/full" >/dev/null 2>&1  ||  { __fail "fortigate_deploy failed with $_fge_ca"; return 1; }
    _fge_want="import,active"
    [ "$_fge_ca" = "ca.cer" ] && _fge_want="import,ca,active"
    _assertText "$_fge_want" "$_fge_seen"  ||  return
  done

  #an empty CA file next to a full chain that is not the cert alone (one with
  #a CA cert, an empty or a cut one) is an error, before anything is imported
  printf "%s\n" "$BEGIN_CERT" leaf "$END_CERT" "$BEGIN_CERT" ca "$END_CERT" >"$_fge_dir/chain"
  printf "%s\n" "$BEGIN_CERT" >"$_fge_dir/broken"
  for _fge_full in chain empty.cer broken; do
    _fge_seen=""
    if fortigate_deploy fw.example.com "$_fge_dir/key" "$_fge_dir/full" "$_fge_dir/empty.cer" "$_fge_dir/$_fge_full" >/dev/null 2>&1; then
      __fail "fortigate_deploy succeeded with an empty CA file next to $_fge_full."
      return 1
    fi
    _assertText "" "$_fge_seen"  ||  return
  done
}

#FortiOS cuts a certificate name to 35 characters (issue 7533): the name that is
#imported, activated, saved and deleted by the next deployment must be the same.
_sh_fortigate_cert_name() {
  if ! grep '35 characters' "$lehome/deploy/fortigate.sh" >/dev/null; then
    _info "Skipped, this fortigate.sh does not limit the certificate name"
    return 0
  fi
  _fcn_dir="$(_kl_tmphome)"
  [ "$_fcn_dir" ] || { __fail "Cannot create a temp dir for fortigate."; return 1; }
  printf "%s\n" key >"$_fcn_dir/key"
  printf "%s\n" cert >"$_fcn_dir/full"
  printf "%s\n" ca >"$_fcn_dir/ca"

  set -- :
  . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
  . "$lehome/deploy/fortigate.sh"  ||  { __fail "Cannot load deploy/fortigate.sh"; return 1; }
  FGT_HOST=fw.example.com
  FGT_TOKEN=test
  FGT_PORT=""
  FGT_LAST_CERT=""
  _fcn_put_fails=""
  #NetBSD sh bypasses a function named like a command that it ran before the
  #last cd. Running the command once more avoids that.
  date >/dev/null
  date() { echo "$_fcn_now"; }
  idn() { echo xn--bcher-kva.example; }
  #the firewall: the names of its certificates in the file certs, the name of
  #the active one in the file active
  _post() {
    _fcn_n="$(echo "$1" | sed -n -e 's/.*"certname": "\([^"]*\)".*/\1/p' -e 's/.*"admin-server-cert": "\([^"]*\)".*/\1/p')"
    [ "$4" = "DELETE" ] && _fcn_n="${2##*/}"
    _fcn_has=""
    grep "^$_fcn_n\$" "$_fcn_dir/certs" >/dev/null && _fcn_has=1
    _fcn_status=error
    case "$4 $2" in
    "POST "*/local/import)
      _fcn_n="$(echo "$_fcn_n" | cut -c 1-35)"
      if ! grep "^$_fcn_n\$" "$_fcn_dir/certs" >/dev/null; then
        echo "$_fcn_n" >>"$_fcn_dir/certs"
        _fcn_status=success
      fi
      ;;
    "POST "*/ca/import)
      _fcn_status=success
      ;;
    "PUT "*)
      if [ "$_fcn_has" ] && [ -z "$_fcn_put_fails" ]; then
        echo "$_fcn_n" >"$_fcn_dir/active"
        _fcn_status=success
      fi
      ;;
    "DELETE "*)
      if [ "$_fcn_has" ]; then
        _fcn_left="$(grep -v "^$_fcn_n\$" "$_fcn_dir/certs")"
        echo "$_fcn_left" >"$_fcn_dir/certs"
        _fcn_status=success
      fi
      ;;
    esac
    echo "{\"status\":\"$_fcn_status\"}"
  }
  #domain, time. Each deployment has its own subshell, like a run of its own.
  _fcn_run() {
    _fcn_now="$2"
    ( fortigate_deploy "$1" "$_fcn_dir/key" "$_fcn_dir/full" "$_fcn_dir/ca" "$_fcn_dir/full" ) >"$_fcn_dir/out" 2>&1
  }
  #all the certs on the firewall, the active one, the saved one
  _fcn_state() {
    _assertText "$1" "$(cat "$_fcn_dir/certs")"  ||  return
    _assertText "$2" "$(cat "$_fcn_dir/active")"  ||  return
    _assertText "$3" "$(_getdeployconf FGT_LAST_CERT; echo "$FGT_LAST_CERT")"  ||  return
  }
  #domain, time, expected name: it is the only one left, active and saved
  _fcn_deploy() {
    _fcn_run "$1" "$2"  ||  { cat "$_fcn_dir/out"; __fail "fortigate_deploy failed for $1 at $2"; return 1; }
    _fcn_state "$3" "$3" "$3"
  }

  #two deployments on the same day, the second one deletes the first cert
  _fcn_i=0
  for _fcn_case in "example.com example.com" "fw-int.ham.example.com fw-int.ham.exam" "*.example.com WILDCARD_.examp" \
    "a-very-long-host-name.department.example.com a-very-long-hos" "$(printf 'b\303\274cher.example') xn--bcher-kva.e"; do
    _fcn_i="$(_math $_fcn_i + 1)"
    DOMAIN_CONF="$_fcn_dir/$_fcn_i.conf"
    : >"$_fcn_dir/certs"
    _fcn_deploy "${_fcn_case% *}" 2026-12-22_16-12-38 "${_fcn_case#* }_2026-12-22_16-12-38"  ||  return
    _fcn_deploy "${_fcn_case% *}" 2026-12-22_16-12-39 "${_fcn_case#* }_2026-12-22_16-12-39"  ||  return
  done

  #the name saved by an older version is longer than the one on the firewall
  DOMAIN_CONF="$_fcn_dir/old.conf"
  echo "fw-int.ham.example.com_2026-10-23_0" >"$_fcn_dir/certs"
  _savedeployconf FGT_LAST_CERT "fw-int.ham.example.com_2026-10-23_04-05-06" 1
  _fcn_deploy fw-int.ham.example.com 2026-12-22_16-12-38 fw-int.ham.exam_2026-12-22_16-12-38  ||  return

  #the activation fails: the previous cert stays on the firewall, active and saved
  _fcn_old=fw-int.ham.exam_2026-12-22_16-12-38
  _fcn_put_fails=1
  if _fcn_run fw-int.ham.example.com 2026-12-22_16-12-39; then
    __fail "fortigate_deploy succeeded although the activation failed."
    return 1
  fi
  _fcn_put_fails=""
  _fcn_state "$_fcn_old
fw-int.ham.exam_2026-12-22_16-12-39" "$_fcn_old" "$_fcn_old"  ||  return

  #the previous cert is not on the firewall any more: its deletion fails once,
  #and the next deployment deletes the cert of this one and succeeds
  DOMAIN_CONF="$_fcn_dir/gone.conf"
  _fcn_new=example.com_2026-12-22_16-12-38
  : >"$_fcn_dir/certs"
  _savedeployconf FGT_LAST_CERT "example.com_2026-10-23_04-05-06" 1
  if _fcn_run example.com 2026-12-22_16-12-38; then
    __fail "fortigate_deploy succeeded although the deletion failed."
    return 1
  fi
  _fcn_state "$_fcn_new" "$_fcn_new" "$_fcn_new"  ||  return
  _fcn_deploy example.com 2026-12-23_16-12-38 example.com_2026-12-23_16-12-38  ||  return
}


le_test_filter_cron_bin() {
  lehome="$DEFAULT_HOME"

  #issue 7135: an ACME_PACKAGED install does not copy the script into
  #LE_WORKING_DIR, and the package manager removes an older copy, so a cron
  #entry left over from a normal install calls a file that is not there any
  #more. installcronjob drops those entries before installing the current one.
  _fcb_crontab='0 1 * * * /usr/bin/backup.sh
54 18 * * * "/home/dev/.acme.sh"/acme.sh --cron --home "/home/dev/.acme.sh" > /dev/null
30 2 * * * /usr/bin/other'
  _fcb_kept='0 1 * * * /usr/bin/backup.sh
30 2 * * * /usr/bin/other'
  _assertText "$_fcb_kept" "$(printf "%s\n" "$_fcb_crontab" | "$lehome/$PROJECT_ENTRY" _filter_cron_bin '"/home/dev/.acme.sh"/acme.sh')"  ||  return

  #an entry calling a different acme.sh is not this install's, so it stays
  _assertText "$_fcb_crontab" "$(printf "%s\n" "$_fcb_crontab" | "$lehome/$PROJECT_ENTRY" _filter_cron_bin '"/opt/acme"/acme.sh')"  ||  return

  #the path is matched literally: the dot of .acme.sh must not match any
  #character the way a regex would. This has to hold without grep -F, which
  #Solaris /usr/bin/grep rejects ("illegal option -- F")
  _fcb_lookalike='54 18 * * * "/home/dev/Xacme.sh"/acme.sh --cron --home "/home/dev/Xacme.sh" > /dev/null'
  _assertText "$_fcb_lookalike" "$(printf "%s\n" "$_fcb_lookalike" | "$lehome/$PROJECT_ENTRY" _filter_cron_bin '"/home/dev/.acme.sh"/acme.sh')"  ||  return

  #a crontab holding nothing but the stale entry filters down to nothing
  _fcb_only='54 18 * * * "/home/dev/.acme.sh"/acme.sh --cron --home "/home/dev/.acme.sh" > /dev/null'
  _assertText "" "$(printf "%s\n" "$_fcb_only" | "$lehome/$PROJECT_ENTRY" _filter_cron_bin '"/home/dev/.acme.sh"/acme.sh')"  ||  return

  #without a path nothing is dropped: never wipe cron jobs on a bad call
  _assertText "$_fcb_crontab" "$(printf "%s\n" "$_fcb_crontab" | "$lehome/$PROJECT_ENTRY" _filter_cron_bin "")"  ||  return

  #empty input stays empty
  _assertText "" "$(printf "" | "$lehome/$PROJECT_ENTRY" _filter_cron_bin '"/home/dev/.acme.sh"/acme.sh')"  ||  return
}


_sh_extract_aki() {
  #issue 7159: the AKI used to be read with "grep -A 1", which Solaris
  #/usr/bin/grep rejects ("illegal option -- A"). The empty result silently
  #breaks the ARI certID, so renewal loses the RFC 9773 renewal window.
  #openssl 1.x prints the value with a "keyid:" prefix
  _aki_v1=$(printf -- '        X509v3 Subject Key Identifier: \n            AA:BB:CC:DD\n        X509v3 Authority Key Identifier: \n            keyid:14:2E:B3:17:B7:58:56:CB\n        X509v3 Basic Constraints: critical\n')
  _assertText "142EB317B75856CB" "$(printf "%s\n" "$_aki_v1" | "$lehome/$PROJECT_ENTRY" _extractAKI)"  ||  return

  #openssl 3.x prints the bare hex value
  _aki_v3=$(printf -- '        X509v3 Authority Key Identifier: \n            14:2E:B3:17:B7:58:56:CB\n        X509v3 Basic Constraints: critical\n')
  _assertText "142EB317B75856CB" "$(printf "%s\n" "$_aki_v3" | "$lehome/$PROJECT_ENTRY" _extractAKI)"  ||  return

  #the Subject Key Identifier must not be mistaken for the Authority one
  _aki_ski=$(printf -- '        X509v3 Subject Key Identifier: \n            AA:BB:CC:DD\n        X509v3 Authority Key Identifier: \n            11:22:33:44\n')
  _assertText "11223344" "$(printf "%s\n" "$_aki_ski" | "$lehome/$PROJECT_ENTRY" _extractAKI)"  ||  return

  #a cert without the extension yields empty output, not garbage
  _assertText "" "$(printf -- 'X509v3 Basic Constraints: critical\nCA:FALSE\n' | "$lehome/$PROJECT_ENTRY" _extractAKI)"  ||  return

  #empty input stays empty
  _assertText "" "$(printf "" | "$lehome/$PROJECT_ENTRY" _extractAKI)"  ||  return
}


#issue 7280 helper: _isARIReplacesRejected answers with its exit status
_ari_rejected_verdict() {
  if "$lehome/$PROJECT_ENTRY" _isARIReplacesRejected "$1" "$2" >/dev/null 2>&1; then
    echo "yes"
  else
    echo "no"
  fi
}

#issue 7280: when the CA rejects the ARI "replaces" field of a newOrder,
#acme.sh must retry the order without it -- switching the ACME server leaves
#a prior cert that belongs to the old CA. RFC 9773 Section 5 mandates a type
#only for the 409 "alreadyReplaced" case, so every other rejection is worded
#per CA, and an accepted order echoes the field back ("MUST reflect that
#field in the response"): the HTTP status has to decide, and a 2xx response
#is never a rejection no matter what it contains.
_sh_ari_replaces_rejected() {
  #ZeroSSL/Sectigo answers 401 with the field name in escaped double quotes,
  #which a needle carrying single quotes never matched
  _arr_401='{"type":"urn:ietf:params:acme:error:unauthorized","status":401,"detail":"The \"replaces\" field does not identify a certificate that belongs to this ACME account"}'
  _assertText "yes" "$(_ari_rejected_verdict 401 "$_arr_401")"  ||  return

  #the one type RFC 9773 Section 5 mandates, on HTTP 409
  _arr_409='{"type":"urn:ietf:params:acme:error:alreadyReplaced","status":409,"detail":"cert is already replaced"}'
  _assertText "yes" "$(_ari_rejected_verdict 409 "$_arr_409")"  ||  return

  #Let's Encrypt rejects a predecessor issued by a different issuer
  _arr_400='{"type":"urn:ietf:params:acme:error:malformed","status":400,"detail":"unable to parse certID"}'
  _assertText "yes" "$(_ari_rejected_verdict 400 "$_arr_400")"  ||  return

  #an accepted order echoes "replaces" back, and its base64url certID can
  #carry the substring ARI: neither may trigger a second newOrder
  _arr_ok='{"status":"pending","identifiers":[{"type":"dns","value":"example.com"}],"replaces":"aYhbARIdGQEHhs3uEe6CuLN4ByNQ.AIdlQyE","finalize":"https://ca/finalize/1"}'
  _assertText "no" "$(_ari_rejected_verdict 201 "$_arr_ok")"  ||  return
  _assertText "no" "$(_ari_rejected_verdict 200 "$_arr_ok")"  ||  return

  #an error unrelated to the field keeps the original failure
  _arr_429='{"type":"urn:ietf:params:acme:error:rateLimited","status":429,"detail":"too many certificates already issued"}'
  _assertText "no" "$(_ari_rejected_verdict 429 "$_arr_429")"  ||  return

  #no status parsed from the headers: nothing to judge on, so no retry
  _assertText "no" "$(_ari_rejected_verdict "" "$_arr_401")"  ||  return
}

#home domain due|later [ca]: an issued cert of https://<ca>/directory (ca.invalid
#by default), due a day ago or in 30 days, with a placeholder cert file. Its
#pre-hook leaves prehook.<domain> in $_rdo_log.
_rdo_cert() {
  _rdo_t="$(date -u "+%s")"
  if [ "$3" = "due" ]; then
    _rdo_t="$(_math "$_rdo_t" - 86400)"
  else
    _rdo_t="$(_math "$_rdo_t" + 2592000)"
  fi
  mkdir -p "$1/$2" "$1/webroot"
  printf "Le_Domain='%s'\nLe_Alt='no'\nLe_Webroot='%s'\nLe_API='https://%s/directory'\nLe_NextRenewTime='%s'\nLe_PreHook='touch %s'\n" \
    "$2" "$1/webroot" "${4:-ca.invalid}" "$_rdo_t" "$_rdo_log/prehook.$2" >"$1/$2/$2.conf"
  echo "placeholder" >"$1/$2/$2.cer"
}

#home [down]: runs renewAll against two CAs, ca.invalid and ca2.invalid, stubbed
#in _get and _post. Each request is a line in $_rdo_log/requests, with the CA
#it went to. With "down" the CAs stop answering after the first ARI request,
#and each request is logged as down:<cert>:<what>.
_rdo_renewall() {
  (
    _rdo_h="$1"
    _rdo_down="$2"
    set -- :
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    LE_WORKING_DIR="$_rdo_h"
    LE_CONFIG_HOME="$_rdo_h"
    CERT_HOME="$_rdo_h"
    CA_HOME="$_rdo_h/ca"
    NO_ARI=""
    FORCE=""
    _send_notify() {
      return 0
    }
    _sleep() {
      return 0
    }
    _getARICertID() {
      echo "$Le_Domain"
    }
    #runs in $(...) and in the subshell of each cert: the CA state is a file
    _get() {
      _rdo_ca="${1#https://}"
      _rdo_ca="${_rdo_ca%%/*}"
      case "$1" in
      https://ca.invalid/directory | https://ca2.invalid/directory) _rdo_what=directory ;;
      https://ca.invalid/ari/* | https://ca2.invalid/ari/*) _rdo_what=ari ;;
      *) _rdo_what="get $1" ;;
      esac
      if [ -f "$_rdo_log/down" ]; then
        echo "down:$Le_Domain:$_rdo_what" >>"$_rdo_log/requests"
        return 7
      fi
      case "$_rdo_what" in
      directory)
        echo "directory:$_rdo_ca" >>"$_rdo_log/requests"
        echo '{"newNonce":"https://@/nonce","newAccount":"https://@/account","newOrder":"https://@/order","revokeCert":"https://@/revoke","keyChange":"https://@/key","renewalInfo":"https://@/ari"}' | sed "s/@/$_rdo_ca/g"
        ;;
      ari)
        echo "ari:$_rdo_ca:${1##*/}" >>"$_rdo_log/requests"
        if [ "$_rdo_down" ]; then
          : >"$_rdo_log/down"
        fi
        #no suggestedWindow: the cert is due at Le_NextRenewTime
        echo '{}'
        ;;
      *)
        echo "$_rdo_what" >>"$_rdo_log/requests"
        return 7
        ;;
      esac
    }
    #no request in this test needs a POST to succeed
    _post() {
      if [ -f "$_rdo_log/down" ]; then
        echo "down:$Le_Domain:post" >>"$_rdo_log/requests"
      else
        echo "post $2" >>"$_rdo_log/requests"
      fi
      return 7
    }
    renewAll >/dev/null 2>&1
  )
}

#acme.sh#7539: --renew-all and --cron read the directory of a CA once for the
#certs that are not due, the ARI check of the next cert of that CA takes it from
#the file renewAll keeps. A due cert reads the directory from the CA: when the
#CA is down, issue() stops in _initAPI before the pre-hook. With the cached
#directory it ran the pre-hook, then retried the nonce for 6 minutes.
le_test_renewall_directory_once() {
  lehome="$DEFAULT_HOME"
  if ! grep '_ACME_DIRECTORY_CACHE' "$lehome/$PROJECT_ENTRY" >/dev/null; then
    _info "Skipped, this acme.sh does not keep the directory across certs"
    return 0
  fi
  _rdo_home="$(_kl_tmphome)"
  _rdo_log="$(_kl_tmphome)"
  if [ -z "$_rdo_home" ] || [ -z "$_rdo_log" ]; then
    __fail "Cannot create a temp dir."
    return 1
  fi

  #three certs that are not due, a and c from one CA, b from another: each CA
  #gets one directory request, and each cert an ARI request at its own CA
  _rdo_cert "$_rdo_home" a.example.com later
  _rdo_cert "$_rdo_home" b.example.com later ca2.invalid
  _rdo_cert "$_rdo_home" c.example.com later
  _rdo_renewall "$_rdo_home"
  _assertText "$(printf '%s\n' directory:ca.invalid ari:ca.invalid:a.example.com directory:ca2.invalid ari:ca2.invalid:b.example.com ari:ca.invalid:c.example.com)" \
    "$(cat "$_rdo_log/requests")"  ||  return

  #the CA goes down after the cert that is not due: no pre-hook runs. The ARI
  #check of a due cert still takes the directory from the file, then issue()
  #asks the CA for it.
  rm -rf "$_rdo_home"/* "$_rdo_log"/*
  _rdo_cert "$_rdo_home" a.example.com later
  _rdo_cert "$_rdo_home" b.example.com due
  _rdo_cert "$_rdo_home" c.example.com due
  _rdo_renewall "$_rdo_home" down
  _assertText "$(printf '%s\n' directory:ca.invalid ari:ca.invalid:a.example.com)" "$(grep -v '^down:' "$_rdo_log/requests")"  ||  return
  _assertnotexists "$_rdo_log/prehook.b.example.com"  ||  return
  _assertnotexists "$_rdo_log/prehook.c.example.com"  ||  return
  _assertText "$(printf '%s\n' down:b.example.com:ari down:b.example.com:directory down:c.example.com:ari down:c.example.com:directory)" \
    "$(grep '^down:' "$_rdo_log/requests" | sort -u)"  ||  return
}

#issue 7519: the availability check of a DoH server fetched the root URL of
#its host. For Cloudflare that URL redirects to another host, so a network
#that blocks only that other host saw a working DoH server as unavailable.
#The check has to send a real query to the endpoint the lookups use, and to
#accept only a successful DNS answer.
_sh_doh_available() {
  if ! grep '^_ns_is_available_impl()' "$lehome/$PROJECT_ENTRY" >/dev/null; then
    _info "Skipped, no DoH query availability check in this branch"
    return 0
  fi
  set -- :
  . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
  #answers only the one body query to $_doh_ep, with the timeout $_doh_t
  _get() {
    [ "$1" = "$_doh_ep?name=example.com&type=A" ] || return 9
    [ -z "$2" ] || return 9
    [ "$_H1" = "accept: application/dns-json" ] || return 9
    [ "$3" = "$_doh_t" ] || return 9
    printf '%s\n' "$_doh_resp"
    return "$_doh_ret"
  }
  _doh_ok='{"Status":0,"TC":false,"RD":true,"RA":true,"AD":true,"CD":false,"Question":[{"name":"example.com","type":1}],"Answer":[{"name":"example.com","type":1,"TTL":111,"data":"104.20.23.154"}]}'

  #each provider is asked on its endpoint, which is the one its lookups use
  _doh_resp="$_doh_ok"
  _doh_ret=0
  for _doh_case in cf=https://cloudflare-dns.com/dns-query google=https://dns.google/resolve ali=https://dns.alidns.com/resolve dp=https://doh.pub/dns-query; do
    _doh_ep="${_doh_case#*=}"
    _doh_t=10
    "_ns_is_available_${_doh_case%%=*}"
    _assertText "${_doh_case%%=*}:0" "${_doh_case%%=*}:$?"  ||  return
    _doh_t=""
    if ! _contains "$("_ns_lookup_${_doh_case%%=*}" example.com A)" "104.20.23.154"; then
      __fail "The ${_doh_case%%=*} lookup does not ask $_doh_ep"
      return 1
    fi
  done
  _doh_t=10

  #a provider that does not answer is passed over for the next one
  _doh_ep="https://dns.google/resolve"
  DOH_USE=""
  _ns_select_doh
  _assertText "$DOH_GOOGLE" "$DOH_USE"  ||  return

  #the forms of a successful status, and a status that only starts with 0
  _doh_ep="https://cloudflare-dns.com/dns-query"
  _doh_resp='{"Status": 0,"TC":false}'
  _ns_is_available_cf
  _assertText "0" "$?"  ||  return
  _doh_resp='{"Status":0}'
  _ns_is_available_cf
  _assertText "0" "$?"  ||  return
  _doh_resp='{"Status":01}'
  _ns_is_available_cf
  _assertText "1" "$?"  ||  return

  #the answer of Aliyun, whose Question is an object, is accepted
  _doh_resp='{"Status":0,"TC":false,"RD":true,"RA":true,"AD":false,"CD":false,"Question":{"name":"example.com.","type":1},"Answer":[{"name":"example.com.","TTL":300,"type":1,"data":"104.20.23.154"}]}'
  _doh_ep="https://dns.alidns.com/resolve"
  _ns_is_available_ali
  _assertText "0" "$?"  ||  return
  _doh_ep="https://cloudflare-dns.com/dns-query"

  #a failed transfer, even one that printed a good answer
  _doh_resp="$_doh_ok"
  _doh_ret=6
  _ns_is_available_cf
  _assertText "1" "$?"  ||  return
  _doh_ret=0

  #a DNS error (SERVFAIL), a web page and an empty body are not an answer
  _doh_resp='{"Status":2,"TC":false,"RD":true,"RA":true,"AD":false,"CD":false,"Question":[{"name":"example.com","type":1}]}'
  _ns_is_available_cf
  _assertText "1" "$?"  ||  return
  _doh_resp='<html><head><title>301 Moved Permanently</title></head></html>'
  _ns_is_available_cf
  _assertText "1" "$?"  ||  return
  _doh_resp=""
  _ns_is_available_cf
  _assertText "1" "$?"  ||  return
}


_sh_setopt_escape() {
  #issue 7213: a saved value holding backslash-digit (e.g. \1 in a deploy
  #command) or an embedded line break made the _setopt replace sed fail
  #AFTER the shell had already truncated the conf file: the whole domain
  #conf was wiped and the cert could not renew any more. Same class as
  #issue 2426 ('|' and '&', escaped since 3.0.5).
  _soe_conf="$(pwd)/setopt_escape.conf"
  printf "%s\n" "Le_Domain='example.com'" "KEY='old'" "TAIL='tail'" >"$_soe_conf"

  #a backslash-digit value is saved intact and the other lines are kept
  "$lehome/$PROJECT_ENTRY" _setopt "$_soe_conf" "KEY" "=" "'back\1slash'"
  _soe_expected="Le_Domain='example.com'
KEY='back\1slash'
TAIL='tail'"
  _assertText "$_soe_expected" "$(cat "$_soe_conf")"  ||  return
  #and it reads back byte for byte
  _assertText "back\1slash" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_soe_conf" "KEY")"  ||  return

  #a plain backslash value survives the save/read round trip (dash's echo
  #used to interpret sequences like \n while rewriting the file)
  "$lehome/$PROJECT_ENTRY" _setopt "$_soe_conf" "KEY" "=" "'C:\path\new folder'"
  _assertText "C:\path\new folder" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_soe_conf" "KEY")"  ||  return

  #the issue 2426 characters still work, also combined with a backslash
  "$lehome/$PROJECT_ENTRY" _setopt "$_soe_conf" "KEY" "=" "'cmd || true & \2'"
  _assertText "cmd || true & \2" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_soe_conf" "KEY")"  ||  return

  #a value with a line break cannot be represented in the line-based conf:
  #it is rejected and the file is left unchanged, never truncated
  _soe_before="$(cat "$_soe_conf")"
  _soe_nl="server1
server2"
  if "$lehome/$PROJECT_ENTRY" _setopt "$_soe_conf" "KEY" "=" "'$_soe_nl'" 2>/dev/null; then
    __fail "a value with a line break must be rejected"
    return 1
  fi
  _assertText "$_soe_before" "$(cat "$_soe_conf")"  ||  return

  #_clear_conf rewrites the whole file: backslash values on OTHER lines
  #must survive the rewrite
  printf "%s\n" "A='1'" "B='C:\path\new folder'" "C='has \c mark'" >"$_soe_conf"
  "$lehome/$PROJECT_ENTRY" _clear_conf "$_soe_conf" "A"
  _soe_cleared="B='C:\path\new folder'
C='has \c mark'"
  _assertText "$_soe_cleared" "$(cat "$_soe_conf")"  ||  return

  rm -f "$_soe_conf"
}

#A value from the CA (e.g. the finalize url) holding a single quote ended the
#quoting _save_conf wrote around it, and the rest ran as shell code when the
#conf was sourced or read back by _read_conf. The quote must be escaped, and
#the value must read back byte for byte.
_sh_save_conf_quote() {
  _scq_conf="$(pwd)/save_conf_quote.conf"
  _scq_mark="$(pwd)/save_conf_quote.mark"
  rm -f "$_scq_conf" "$_scq_mark"
  printf "%s\n" "Le_Domain='example.com'" >"$_scq_conf"

  _scq_val="http://ca/finalize';touch \"$_scq_mark\";unused='x"
  #first save appends the line
  "$lehome/$PROJECT_ENTRY" _save_conf "$_scq_conf" "Le_OrderFinalize" "$_scq_val"
  _assertText "$_scq_val" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_scq_conf" "Le_OrderFinalize")"  ||  return
  #second save replaces it through the _setopt sed
  _scq_val2="'it''s' \$(touch \"$_scq_mark\") \`touch \"$_scq_mark\"\` \\ & |'"
  "$lehome/$PROJECT_ENTRY" _save_conf "$_scq_conf" "Le_OrderFinalize" "$_scq_val2"
  _assertText "$_scq_val2" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_scq_conf" "Le_OrderFinalize")"  ||  return

  #sourcing the conf, as the renew and info paths do, runs nothing either
  _scq_sourced="$(
    . "$_scq_conf"
    printf "%s" "$Le_OrderFinalize"
  )"
  _assertText "$_scq_val2" "$_scq_sourced"  ||  return
  _assertText "example.com" "$("$lehome/$PROJECT_ENTRY" _read_conf "$_scq_conf" "Le_Domain")"  ||  return
  if [ -e "$_scq_mark" ]; then
    rm -f "$_scq_mark"
    __fail "A single quote in a saved value ran shell code"
    return 1
  fi

  #a value without a quote is written as before
  "$lehome/$PROJECT_ENTRY" _save_conf "$_scq_conf" "Le_OrderFinalize" "https://ca/finalize/1"
  _assertText "Le_Domain='example.com'
Le_OrderFinalize='https://ca/finalize/1'" "$(cat "$_scq_conf")"  ||  return

  rm -f "$_scq_conf"
}

#Every value from the CA that goes into the '#' and ',' separated vlist is
#checked, and a hook name is a plain name: a challenge token holding '#'
#shifted the vlist fields so that a dns hook name became a path, and
#_findHook then sourced any file under the home as a hook (account.json,
#a domain conf).
_sh_ca_value_checks() {
  for _cvc_ok in dns_cf dns_ali deploy_x my-hook A_1; do
    if ! "$lehome/$PROJECT_ENTRY" _is_hook_name "$_cvc_ok"; then
      __fail "_is_hook_name rejected $_cvc_ok"
      return 1
    fi
  done
  for _cvc_bad in "" "ca/127.0.0.1/directory/account.json" "../x" "/x" "dns_cf.sh" "a#b" "a b" "a;b" "\$(x)"; do
    if "$lehome/$PROJECT_ENTRY" _is_hook_name "$_cvc_bad"; then
      __fail "_is_hook_name accepted '$_cvc_bad'"
      return 1
    fi
  done

  for _cvc_ok in "LoqXcYV8q5ONbJQxbmR7SCTNo3tiAXDfowyjxAjEuX0" "a-b_c" "0"; do
    if ! "$lehome/$PROJECT_ENTRY" _is_acme_token "$_cvc_ok"; then
      __fail "_is_acme_token rejected $_cvc_ok"
      return 1
    fi
  done
  for _cvc_bad in "" "X#Y#dns-01#ca/x/account.json#Z" "a.b" "a=" "a/b" "a+b" "a,b" "a b" "\$(x)"; do
    if "$lehome/$PROJECT_ENTRY" _is_acme_token "$_cvc_bad"; then
      __fail "_is_acme_token accepted '$_cvc_bad'"
      return 1
    fi
  done

  for _cvc_ok in "https://acme-v02.api.letsencrypt.org/acme/chall/1/2/aBc-_9" "http://127.0.0.1:14000/authz/1" "https://ca.test/a?b=c&d=e%20f;g~h@i!j+k" "https://[::1]:14000/chall/1"; do
    if ! "$lehome/$PROJECT_ENTRY" _is_safe_url "$_cvc_ok"; then
      __fail "_is_safe_url rejected $_cvc_ok"
      return 1
    fi
  done
  #busybox ash (alpine) dropped the whole character set when it held \[ \]
  #escapes, and then every one of these urls passed: one of each character
  #class outside the set, the brackets of an IPv6 host above stay accepted
  for _cvc_bad in "" "https://" "ftp://ca.test/x" "ca.test/x" "http://ca/finalize';x" "http://ca/a#b" "http://ca/a,b" "http://ca/a b" "http://ca/\$(x)" "http://ca/\`x\`" "http://ca/a\"b" "http://ca/a\\b" "http://ca/(x)" "http://ca/a*b" "http://ca/a^b" "http://ca/a{b}" "http://ca/a|b" "http://ca/a<b>"; do
    if "$lehome/$PROJECT_ENTRY" _is_safe_url "$_cvc_bad"; then
      __fail "_is_safe_url accepted '$_cvc_bad'"
      return 1
    fi
  done

  #_findHook refuses a path, even when the file exists under the home
  _cvc_home="$(pwd)/ca_value_checks_home"
  mkdir -p "$_cvc_home/ca/x"
  printf "%s\n" "{}" >"$_cvc_home/ca/x/account.json"
  _assertText "" "$(LE_WORKING_DIR="$_cvc_home" "$lehome/$PROJECT_ENTRY" _findHook "example.com" dnsapi "ca/x/account.json" 2>/dev/null)"  ||  return
  rm -f "$_cvc_home/ca/x/account.json"
  #and returns nothing for a hook it cannot find, not a path left over in
  #d_api from an earlier lookup
  _assertText "" "$(d_api="/stale/dns_x.sh" "$lehome/$PROJECT_ENTRY" _findHook "" dnsapi "dns_no_such_hook" 2>/dev/null)"  ||  return
  #_SCRIPT_HOME is set by _initpath, which a direct function call skips
  _cvc_found="$(_SCRIPT_HOME="$lehome" "$lehome/$PROJECT_ENTRY" _findHook "" dnsapi "dns_cf")"
  case "$_cvc_found" in
  */dnsapi/dns_cf.sh) _cvc_verdict=found ;;
  *) _cvc_verdict="not found: $_cvc_found" ;;
  esac
  _assertText "found" "$_cvc_verdict"  ||  return

  #_exists takes the name as a name, never as shell code
  _cvc_mark="$(pwd)/ca_value_checks.mark"
  rm -f "$_cvc_mark"
  "$lehome/$PROJECT_ENTRY" _exists "x;touch $_cvc_mark" >/dev/null 2>&1
  if [ -e "$_cvc_mark" ]; then
    rm -f "$_cvc_mark"
    __fail "_exists ran its argument as shell code"
    return 1
  fi
}

#env: reads HTTPS_INSECURE after __initHome and _initpath under the scratch
#config home, in a subshell, the same way _gae_read reads the account email
#(see there for why each variable is set or cleared).
_insecure_read() {
  _ir_env="$1"
  (
    LE_CONFIG_HOME="$_ir_home"
    export LE_CONFIG_HOME
    HTTPS_INSECURE="$_ir_env"
    export HTTPS_INSECURE
    set --
    . "$lehome/$PROJECT_ENTRY" >/dev/null 2>&1
    ACCOUNT_CONF_PATH=""
    CA_HOME=""
    CA_CONF=""
    __initHome >/dev/null 2>&1
    _initpath >/dev/null 2>&1
    printf "%s" "$HTTPS_INSECURE"
  )
}

#--insecure applies to the run it is given to only. Older versions saved
#HTTPS_INSECURE to account.conf, and every later run, cron renewals included,
#sourced it back and skipped the certificate check of the CA for good.
le_test_insecure_not_saved() {
  lehome="$DEFAULT_HOME"
  _ir_home="$(pwd)/insecure_home"
  mkdir -p "$_ir_home"
  printf "%s\n" "HTTPS_INSECURE='1'" >"$_ir_home/account.conf"

  #the saved value is ignored
  _assertText "" "$(_insecure_read "")"  ||  return
  #the live one (--insecure, or the environment) still applies
  _assertText "1" "$(_insecure_read "1")"  ||  return

  rm -f "$_ir_home/account.conf"
}


_sh_conf_skip_unchanged() {
  #issue 7335: _setopt and _clear_conf rewrote the conf even when nothing
  #changed, and each write is a temp file plus a rename, which made deploys
  #slow on some storage. The conf ends without a line break and any write
  #adds one, so the bytes stay the same only when nothing was written.
  _csu_conf="$(pwd)/conf_skip_unchanged.conf"
  _csu_ref="$(pwd)/conf_skip_unchanged.ref"
  printf "%s\n%s" "SAVED_DEPLOY_CSU='v1'" "Le_Domain='example.com'" >"$_csu_conf"
  printf "%s\n%s" "SAVED_DEPLOY_CSU='v1'" "Le_Domain='example.com'" >"$_csu_ref"

  #saving the value that is already saved writes nothing
  "$lehome/$PROJECT_ENTRY" _setopt "$_csu_conf" "SAVED_DEPLOY_CSU" "=" "'v1'"
  if ! _pf_same_bytes "$_csu_ref" "$_csu_conf"; then
    __fail "_setopt rewrote the conf for an unchanged value"
    return 1
  fi

  #clearing a key that is not there writes nothing
  "$lehome/$PROJECT_ENTRY" _clear_conf "$_csu_conf" "DEPLOY_CSU"
  if ! _pf_same_bytes "$_csu_ref" "$_csu_conf"; then
    __fail "_clear_conf rewrote the conf for a missing key"
    return 1
  fi

  #a deploy hook re-saving its value: neither the save nor the legacy key
  #clear in _savedeployconf writes
  DOMAIN_CONF="$_csu_conf" "$lehome/$PROJECT_ENTRY" _savedeployconf DEPLOY_CSU "v1"
  if ! _pf_same_bytes "$_csu_ref" "$_csu_conf"; then
    __fail "_savedeployconf rewrote the conf for an unchanged value"
    return 1
  fi

  #a changed value is still written, and the other line is kept
  "$lehome/$PROJECT_ENTRY" _setopt "$_csu_conf" "SAVED_DEPLOY_CSU" "=" "'v2'"
  _csu_expected="SAVED_DEPLOY_CSU='v2'
Le_Domain='example.com'"
  _assertText "$_csu_expected" "$(cat "$_csu_conf")"  ||  return

  #a key that is there is still cleared
  "$lehome/$PROJECT_ENTRY" _clear_conf "$_csu_conf" "SAVED_DEPLOY_CSU"
  _assertText "Le_Domain='example.com'" "$(cat "$_csu_conf")"  ||  return

  rm -f "$_csu_conf" "$_csu_ref"
}

#domain conf, key
_ich_read() {
  DOMAIN_CONF="$1" "$lehome/$PROJECT_ENTRY" _readdomainconf "$2"
}

#domain, domain conf
_ich_steps() {
  _ich_renew='echo "renew"; true'

  #given hooks are saved and read back unchanged
  if ! "$lehome/$PROJECT_ENTRY" --install-cert -d "$1" --pre-hook "echo pre" --renew-hook "$_ich_renew" >/dev/null 2>&1; then
    __fail "--install-cert with hooks failed"
    return 1
  fi
  _assertText "echo pre" "$(_ich_read "$2" Le_PreHook)"  ||  return
  _assertText "$_ich_renew" "$(_ich_read "$2" Le_RenewHook)"  ||  return

  #a hook that is not given is kept
  if ! "$lehome/$PROJECT_ENTRY" --install-cert -d "$1" >/dev/null 2>&1; then
    __fail "--install-cert without hooks failed"
    return 1
  fi
  _assertText "echo pre" "$(_ich_read "$2" Le_PreHook)"  ||  return
  _assertText "$_ich_renew" "$(_ich_read "$2" Le_RenewHook)"  ||  return

  #"no" clears that hook only
  if ! "$lehome/$PROJECT_ENTRY" --install-cert -d "$1" --pre-hook no >/dev/null 2>&1; then
    __fail "--install-cert --pre-hook no failed"
    return 1
  fi
  _assertText "" "$(_ich_read "$2" Le_PreHook)"  ||  return
  _assertText "$_ich_renew" "$(_ich_read "$2" Le_RenewHook)"  ||  return
}

le_test_installcert_hooks() {
  lehome="$DEFAULT_HOME"

  #PR 7346: --install-cert saves --pre-hook/--post-hook/--renew-hook, so the
  #hooks of an issued cert change without a reissue. The fake cert dir is
  #removed on every path, or later cases would try to renew it.
  _ich_d="installcert-hooks.example"
  mkdir -p "$lehome/$_ich_d"
  printf "%s\n" "Le_Domain='$_ich_d'" >"$lehome/$_ich_d/$_ich_d.conf"

  _ich_steps "$_ich_d" "$lehome/$_ich_d/$_ich_d.conf"
  _ich_ret="$?"
  rm -rf "$lehome/$_ich_d"
  return "$_ich_ret"
}


le_test_installcronjob_no_wipe() {
  lehome="$DEFAULT_HOME"

  #installcronjob pipes 'crontab -l' back into 'crontab -'; if the listing
  #fails while the user has jobs, that would replace the whole crontab with
  #just the acme.sh entry (issue 3079). The fake crontab below simulates the
  #three listing outcomes and records what gets written.
  _icj_dir="$lehome/icj_fakebin"
  mkdir -p "$_icj_dir"
  cat >"$_icj_dir/crontab" <<'ICJEOF'
#!/bin/sh
_dir="$(dirname "$0")"
_mode="$(cat "$_dir/mode")"
if [ "$1" = "-l" ]; then
  case "$_mode" in
  fail)
    echo "crontab: temporary failure" >&2
    exit 1
    ;;
  none)
    echo "no crontab for tester" >&2
    exit 1
    ;;
  jobs)
    echo "1 2 * * * /bin/existing-job"
    ;;
  esac
  exit 0
fi
cat >"$_dir/crontab.state"
ICJEOF
  chmod +x "$_icj_dir/crontab"

  #listing fails: must refuse and must not touch the crontab
  echo "fail" >"$_icj_dir/mode"
  if PATH="$_icj_dir:$PATH" "$lehome/$PROJECT_ENTRY" --install-cronjob >/dev/null 2>&1; then
    __fail "install-cronjob must fail when the cron jobs can not be listed"
    return 1
  fi
  if [ -f "$_icj_dir/crontab.state" ]; then
    __fail "the crontab was modified although the job list could not be read"
    return 1
  fi

  #no crontab yet: a fresh install must still work
  echo "none" >"$_icj_dir/mode"
  _assertcmd "PATH=\"$_icj_dir:\$PATH\" \"$lehome/$PROJECT_ENTRY\" --install-cronjob" || return
  if ! grep "$PROJECT_ENTRY --cron" "$_icj_dir/crontab.state" >/dev/null 2>&1; then
    __fail "the cron entry was not installed into an empty crontab"
    return 1
  fi

  #existing jobs must ride along unchanged
  echo "jobs" >"$_icj_dir/mode"
  _assertcmd "PATH=\"$_icj_dir:\$PATH\" \"$lehome/$PROJECT_ENTRY\" --install-cronjob" || return
  if ! grep "/bin/existing-job" "$_icj_dir/crontab.state" >/dev/null 2>&1; then
    __fail "the existing cron job was dropped from the crontab"
    return 1
  fi
  if ! grep "$PROJECT_ENTRY --cron" "$_icj_dir/crontab.state" >/dev/null 2>&1; then
    __fail "the cron entry was not appended next to the existing jobs"
    return 1
  fi
}


#runs acme.sh --info with the given options in a home of its own, starting
#from an empty account.conf: it must succeed, and must not run out of
#arguments (dash exits on a failed shift, bash in POSIX mode warns).
#sh runs it: the install gives the installed copy a bash shebang where there
#is bash, and plain bash ignores a failed shift without a word.
_lov_run() {
  : >"$_lov_home/account.conf"
  #only stderr is kept: stdout is the account.conf that --info prints.
  #An inherited config home or account conf would take the place of --home.
  _lov_err="$(LE_CONFIG_HOME="" ACCOUNT_CONF_PATH="" sh "$lehome/$PROJECT_ENTRY" --info --home "$_lov_home" "$@" 2>&1 >/dev/null)"
  _lov_rc="$?"
  _lov_shift=no
  case "$_lov_err" in
  *"shift: "*) _lov_shift=yes ;;
  esac
  if [ "$_lov_rc" != "0" ] || [ "$_lov_shift" = "yes" ]; then
    __fail "acme.sh --info $*: exit code $_lov_rc, stderr: $_lov_err"
    return 1
  fi
}

#the saved line of the key, or nothing
_lov_saved() {
  grep "^$1=" "$_lov_home/account.conf" 2>/dev/null
}

#--log and --syslog take an optional value. As the last argument there was
#none to shift, and the shift that ends each turn of the option loop then had
#no argument left: dash exited with "shift: can't shift that many" before
#anything was saved.
le_test_log_option_value() {
  lehome="$DEFAULT_HOME"
  _lov_home="$(pwd)/log_option_home"
  mkdir -p "$_lov_home"

  #--log as the last argument means the default file
  _lov_run --log || return
  _assertText "LOG_FILE='$_lov_home/acme.sh.log'" "$(_lov_saved LOG_FILE)" || return
  _lov_run --logfile || return
  _assertText "LOG_FILE='$_lov_home/acme.sh.log'" "$(_lov_saved LOG_FILE)" || return
  #an option after a bare --log is not taken as the file
  _lov_run --log --log-level 2 || return
  _assertText "LOG_FILE='$_lov_home/acme.sh.log'" "$(_lov_saved LOG_FILE)" || return
  _assertText "LOG_LEVEL='2'" "$(_lov_saved LOG_LEVEL)" || return
  #a given file is taken, as the last argument too
  _lov_run --log "$_lov_home/custom.log" || return
  _assertText "LOG_FILE='$_lov_home/custom.log'" "$(_lov_saved LOG_FILE)" || return
  #and the option after it is still read
  _lov_run --log "$_lov_home/custom.log" --log-level 2 || return
  _assertText "LOG_FILE='$_lov_home/custom.log'" "$(_lov_saved LOG_FILE)" || return
  _assertText "LOG_LEVEL='2'" "$(_lov_saved LOG_LEVEL)" || return
  #an empty file is taken too, and means the default file
  _lov_run --log "" --log-level 2 || return
  _assertText "LOG_FILE='$_lov_home/acme.sh.log'" "$(_lov_saved LOG_FILE)" || return
  _assertText "LOG_LEVEL='2'" "$(_lov_saved LOG_LEVEL)" || return

  #SYS_LOG is saved only when there is a logger command
  _lov_level3=""
  _lov_level6=""
  if _exists logger; then
    _lov_level3="SYS_LOG='3'"
    _lov_level6="SYS_LOG='6'"
  fi
  #--syslog as the last argument means the default level, 3
  _lov_run --syslog || return
  _assertText "$_lov_level3" "$(_lov_saved SYS_LOG)" || return
  #an option after a bare --syslog is not taken as the level
  _lov_run --syslog --log-level 2 || return
  _assertText "$_lov_level3" "$(_lov_saved SYS_LOG)" || return
  _assertText "LOG_LEVEL='2'" "$(_lov_saved LOG_LEVEL)" || return
  #a given level is taken, as the last argument too
  _lov_run --syslog 6 || return
  _assertText "$_lov_level6" "$(_lov_saved SYS_LOG)" || return
  #and the option after it is still read
  _lov_run --syslog 6 --log-level 2 || return
  _assertText "$_lov_level6" "$(_lov_saved SYS_LOG)" || return
  _assertText "LOG_LEVEL='2'" "$(_lov_saved LOG_LEVEL)" || return
  #an empty level is taken too, and means the default level
  _lov_run --syslog "" --log-level 2 || return
  _assertText "$_lov_level3" "$(_lov_saved SYS_LOG)" || return
  _assertText "LOG_LEVEL='2'" "$(_lov_saved LOG_LEVEL)" || return
}


#expected,  actual
_assertText() {
  if [ "$1" != "$2" ]; then
    __fail "Expected: $1 , but was: $2"
    return 1
  fi
  return 0
}


#####################################

if [ "$1" ] ; then
  CASE="$1"
fi

_date_u

_setup

_ret=0

total=$(grep ^le_test_  $FILE_NAME | wc -l | tr -d ' ')
num=1
for t in $(grep ^le_test_  $FILE_NAME | cut -d '(' -f 1) 
do
  if [ -z "$CASE" ] ; then
    __green "Progress: "
    __green "$num/"
    [ "$_ret" = "0" ] && __green "$_ret" || __red "$_ret"
    __green "/$total"

    printf "\n"
    num=$(_math $num + 1)
  fi
  _rr=0
  _debug t "$t"
  _case_log="$t.log"
  if [ -z "$CASE" ] || _hasfield "$CASE" "$t"; then
    _saved_log="$LOG_FILE"
    export LOG_FILE="$_case_log"
    _run "$t"
    _rr="$?"
    export LOG_FILE="$_saved_log"
    cat "$_case_log" >> "$LOG_FILE"
    _debug "_rr" "$_rr"
    _ret=$(_math $_ret + $_rr)
    _debug _ret "$_ret"
  fi
  if [ -e "$_case_log" ]; then
    chmod o+r "$_case_log"
  fi

  if [ "$_ret" != "0" ] ; then
    if [ "$TRAVIS" = "true" ] || [ "$CI" = "true" ] ; then
      cat "$_case_log"
      break
    fi
    if [ "$DEBUG" ] || [ "$DEBUGING" ] ; then 
      break;
    fi
  fi
  if [ "$CASE" = "$t" ] ; then
    break;
  fi
done

if [ "$CF_PID" ] ; then
  kill -9 "$CF_PID"
  if [ "$_ret" != "0" ]; then
    cat "$ng_temp_1"
  fi
fi

if [ -e "$LOG_FILE" ]; then
  chmod o+r "$LOG_FILE"
fi

exit $_ret

