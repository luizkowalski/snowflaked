set -eu

mkdir -p tmp/tla
jar=tmp/tla/tla2tools.jar
sha256=b6cd3c359d6b9f5ee8af6699fb8e0e87606cbbff644954fbe79fd8f4b68da6f7

if ! echo "$sha256  $jar" | shasum -a 256 -c - >/dev/null 2>&1; then
  curl -fsSL https://github.com/tlaplus/tlaplus/releases/download/v1.8.0/tla2tools.jar -o "$jar"
  echo "$sha256  $jar" | shasum -a 256 -c -
fi

check() {
  local model=$1 expected=$2 status=0 log="tmp/tla/$1.log"
  java -XX:+UseParallelGC -Xmx512m -jar "$jar" -noGenerateSpecTE -metadir tmp/tla/states \
    -config "test/tla/$model.cfg" test/tla/Snowflake.tla >"$log" 2>&1 || status=$?

  if [[ $expected == pass && $status == 0 ]]; then
    echo "$model passed"
    grep 'distinct states found' "$log"
  elif [[ $expected == collision && $status == 12 ]] && grep -Fxq 'Error: Invariant Unique is violated.' "$log"; then
    echo "$model reproduced the expected collision. See $log"
  else
    echo "$model failed. Expected $expected"
    cat "$log"
    exit 1
  fi
}

check contention pass
check machines pass
check fork pass
check wrap pass
check shared_machine collision
check restart collision
check unchecked_wrap collision
