allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
    if (project.name != "app") {
        project.afterEvaluate {
            extensions.findByType(com.android.build.gradle.BaseExtension::class.java)?.let { ext ->
                ext.ndkVersion = "30.0.15729638"
            }
            if (project.name == "tflite_flutter") {
                tasks.matching { it.name.contains("Kotlin") }.configureEach {
                    val m = this.javaClass.methods.firstOrNull { it.name == "getCompilerOptions" }
                    if (m != null) {
                        val opts = m.invoke(this)
                        val jvmProp = opts.javaClass.methods.firstOrNull { it.name == "getJvmTarget" }?.invoke(opts)
                        val enumCls = Class.forName("org.jetbrains.kotlin.gradle.dsl.JvmTarget")
                        val fromTarget = enumCls.getMethod("fromTarget", String::class.java)
                        val jvmTargetVal = fromTarget.invoke(null, "11")
                        jvmProp?.javaClass?.getMethod("set", Any::class.java)?.invoke(jvmProp, jvmTargetVal)
                    }
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
