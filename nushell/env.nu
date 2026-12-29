# env.nu
#
# Installed by:
# version = "0.116.1"
#
# Previously, environment variables were typically configured in `env.nu`.
# In general, most configuration can and should be performed in `config.nu`
# or one of the autoload directories.
#
# This file is generated for backwards compatibility for now.
# It is loaded before config.nu and login.nu
#
# See https://www.nushell.sh/book/configuration.html
#
# Also see `help config env` for more options.
#
# You can remove these comments if you want or leave
# them for future reference.

# Default JDK: Amazon Corretto 25, the fleet's build toolchain.
# java/javac already resolve here via /usr/bin shims; this pins JAVA_HOME
# so Gradle and the Kotlin toolchain never guess.
$env.JAVA_HOME = "/Library/Java/JavaVirtualMachines/amazon-corretto-25.jdk/Contents/Home"
