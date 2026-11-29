import java.io.StringReader
import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
}

// One version for module and app: read it from the module's module.prop.
val moduleProp = Properties().apply {
    load(StringReader(providers.fileContents(rootProject.layout.projectDirectory.file("../module/module.prop")).asText.get()))
}

// Release signing only when CI provides the key (PKCS#12, alias "release", one password).
val signingKeystore: String? = providers.environmentVariable("SIGNING_KEYSTORE").orNull

android {
    namespace = "io.github.philpav.fallbackbatterygauge"
    compileSdk = 37

    defaultConfig {
        applicationId = "io.github.philpav.fallbackbatterygauge"
        minSdk = 33
        targetSdk = 37
        versionCode = moduleProp.getProperty("versionCode").toInt()
        versionName = moduleProp.getProperty("version")
    }

    signingConfigs {
        if (signingKeystore != null) {
            create("release") {
                storeFile = file(signingKeystore)
                storePassword = providers.environmentVariable("SIGNING_PASSWORD").get()
                keyAlias = "release"
                keyPassword = storePassword
                storeType = "pkcs12"
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            if (signingKeystore != null) signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    testImplementation(libs.junit)
}
