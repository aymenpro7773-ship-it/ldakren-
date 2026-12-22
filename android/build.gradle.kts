import org.gradle.api.plugins.ExtensionAware

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    if (project.name != "app") {
        val fixPluginAndroid = {
            val androidExt = extensions.findByName("android")
            if (androidExt != null) {
                try {
                    val getCompileSdk = androidExt.javaClass.methods.firstOrNull {
                        it.name == "getCompileSdk" && it.parameterCount == 0
                    }
                    val currentSdk = (getCompileSdk?.invoke(androidExt) as? Number)?.toInt()
                    if (currentSdk == null || currentSdk < 35) {
                        val setCompileSdk = androidExt.javaClass.methods.firstOrNull {
                            it.name == "setCompileSdk" && it.parameterCount == 1 &&
                                (it.parameterTypes[0] == Int::class.javaObjectType ||
                                    it.parameterTypes[0] == Int::class.javaPrimitiveType)
                        }
                        if (setCompileSdk != null) {
                            setCompileSdk.invoke(androidExt, 35)
                        } else {
                            val setCompileSdkVersion = androidExt.javaClass.methods.firstOrNull {
                                it.name == "setCompileSdkVersion" && it.parameterCount == 1 &&
                                    it.parameterTypes[0] == Int::class.javaPrimitiveType
                            }
                            setCompileSdkVersion?.invoke(androidExt, 35)
                        }
                    }
                } catch (_: Exception) {
                }

                try {
                    val getNs = androidExt.javaClass.methods.firstOrNull {
                        it.name == "getNamespace" && it.parameterCount == 0
                    }
                    val currentNs = getNs?.invoke(androidExt) as? String
                    if (currentNs.isNullOrBlank()) {
                        val setNs = androidExt.javaClass.methods.firstOrNull {
                            it.name == "setNamespace" && it.parameterCount == 1 &&
                                it.parameterTypes[0] == String::class.java
                        }
                        val fallback = project.group.toString()
                            .takeIf { it.isNotBlank() && it != "unspecified" }
                            ?: "com.aymen.azkari.${project.name.replace("-", "_")}"
                        setNs?.invoke(androidExt, fallback)
                    }
                } catch (_: Exception) {
                }

                try {
                    val flutterMap = mapOf(
                        "compileSdkVersion" to 35,
                        "minSdkVersion" to 23,
                        "targetSdkVersion" to 35,
                    )
                    val extra = extensions.extraProperties
                    if (!extra.has("flutter")) {
                        extra.set("flutter", flutterMap)
                    }
                    if (androidExt is ExtensionAware) {
                        val extProps = androidExt.extensions.extraProperties
                        if (!extProps.has("flutter")) {
                            extProps.set("flutter", flutterMap)
                        }
                    }
                } catch (_: Exception) {
                }
            }
        }

        plugins.withId("com.android.library") {
            fixPluginAndroid()
            if (!state.executed) {
                afterEvaluate { fixPluginAndroid() }
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
