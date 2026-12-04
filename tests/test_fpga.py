from __future__ import annotations

import argparse
import contextlib
import importlib.util
import io
import os
from pathlib import Path
import stat
import sys
import tempfile
import threading
import unittest
from unittest import mock


MODULE_PATH = Path(__file__).resolve().parents[1] / "tools" / "fpga.py"
SPEC = importlib.util.spec_from_file_location("fpga_cli", MODULE_PATH)
assert SPEC and SPEC.loader
fpga = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = fpga
SPEC.loader.exec_module(fpga)


class FpgaCliTests(unittest.TestCase):
    def make_project(self, root: Path, *, extra_design_key: str = "") -> None:
        board_dir = root / "boards" / "test_board"
        design_dir = root / "designs" / "001_test"
        (design_dir / "rtl").mkdir(parents=True)
        (design_dir / "constraints").mkdir()
        (design_dir / "sim").mkdir()
        board_dir.mkdir(parents=True)
        (board_dir / "board.toml").write_text(
            'name = "test_board"\ndevice = "TEST-PART"\ndevice_version = "A"\n'
            'clock_hz = 100\nprogrammer_device = "TEST-DEVICE"\n'
            'programmer_cable = "USB Debugger A"\nprogrammer_cable_index = 4\n'
            'use_sspi_as_gpio = false\nuse_i2c_as_gpio = false\nuse_cpu_as_gpio = false\n'
            'use_ready_as_gpio = false\nuse_done_as_gpio = false\n',
            encoding="utf-8",
        )
        (design_dir / "rtl" / "top.sv").write_text("module top; endmodule\n", encoding="utf-8")
        (design_dir / "constraints" / "top.cst").write_text("// test\n", encoding="utf-8")
        (design_dir / "sim" / "tb.sv").write_text("module tb; endmodule\n", encoding="utf-8")
        (design_dir / "design.toml").write_text(
            'name = "001_test"\nboard = "test_board"\ntop = "top"\n'
            'sources = ["rtl/top.sv"]\nconstraints = ["constraints/top.cst"]\n'
            f'testbench = "sim/tb.sv"\n{extra_design_key}',
            encoding="utf-8",
        )

    def test_repository_manifest_loads(self) -> None:
        designs = fpga.discover_designs(MODULE_PATH.parents[1])
        self.assertEqual(
            set(designs),
            {
                "001_blink", "002_button", "003_uart_tx", "004_pll", "005_bram",
                "006_sdram_init", "007_sdram_bist", "008_sdram_burst",
                "009_sdram_uart", "010_i2s_loopback", "011_i2s_tone",
            },
        )
        self.assertEqual(designs["001_blink"].top, "top")

    def test_unknown_manifest_key_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.make_project(root, extra_design_key='unexpected = true\n')
            with self.assertRaisesRegex(fpga.FpgaError, "unknown key"):
                fpga.discover_designs(root)

    def test_missing_referenced_file_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.make_project(root)
            (root / "designs" / "001_test" / "rtl" / "top.sv").unlink()
            with self.assertRaisesRegex(fpga.FpgaError, "referenced file not found"):
                fpga.discover_designs(root)

    def test_common_source_is_allowed_but_other_escape_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.make_project(root)
            common = root / "common" / "rtl"
            common.mkdir(parents=True)
            (common / "shared.sv").write_text("module shared; endmodule\n", encoding="utf-8")
            manifest = root / "designs" / "001_test" / "design.toml"
            text = manifest.read_text(encoding="utf-8")
            manifest.write_text(
                text.replace(
                    'sources = ["rtl/top.sv"]',
                    'sources = ["rtl/top.sv", "../../common/rtl/shared.sv"]',
                ),
                encoding="utf-8",
            )
            design = fpga.discover_designs(root)["001_test"]
            self.assertIn((common / "shared.sv").resolve(), design.sources)

            outside = root / "outside.sv"
            outside.write_text("module outside; endmodule\n", encoding="utf-8")
            manifest.write_text(
                manifest.read_text(encoding="utf-8").replace(
                    '"../../common/rtl/shared.sv"', '"../../outside.sv"'
                ),
                encoding="utf-8",
            )
            with self.assertRaisesRegex(fpga.FpgaError, "design directory or common"):
                fpga.discover_designs(root)

    def test_sim_sources_used_for_sim_only_and_excluded_from_gowin_tcl(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            common_sim = root / "common" / "sim"
            common_sim.mkdir(parents=True)
            model = common_sim / "model.sv"
            model.write_text("module model; endmodule\n", encoding="utf-8")
            self.make_project(root, extra_design_key='sim_sources = ["../../common/sim/model.sv"]\n')
            design = fpga.discover_designs(root)["001_test"]
            board = fpga.load_board(design.board_name, root)
            self.assertEqual(design.sim_sources, (model.resolve(),))

            tcl = fpga.generate_gowin_tcl(design, board, root / "build")
            self.assertNotIn("model.sv", tcl)

            sim_cmd = fpga.sim_compile_command(Path("iverilog.exe"), design, root / "sim.vvp")
            self.assertIn(str(model.resolve()), sim_cmd)
            self.assertEqual(sim_cmd[-1], str(design.testbench))

    def test_environment_tool_override_has_priority(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            executable = Path(directory) / "custom-gw_sh.exe"
            executable.touch()
            resolved = fpga.resolve_tool("gowin", {"TANG_GOWIN_SH": str(executable), "PATH": ""})
            self.assertEqual(resolved, executable.resolve())

    def test_tcl_quote_normalizes_windows_paths(self) -> None:
        self.assertEqual(fpga.tcl_quote(r"C:\Program Files\Gowin\file.sv"), "{C:/Program Files/Gowin/file.sv}")

    def test_generated_tcl_contains_sources_and_device(self) -> None:
        design = fpga.get_design("001_blink")
        board = fpga.load_board(design.board_name)
        text = fpga.generate_gowin_tcl(design, board, Path("C:/build folder"))
        self.assertIn(board.device, text)
        self.assertIn("-device_version {A}", text)
        self.assertIn("-force", text)
        self.assertIn("set_option -use_sspi_as_gpio 1", text)
        self.assertIn("set_option -use_i2c_as_gpio 1", text)
        self.assertIn("set_option -use_cpu_as_gpio 1", text)
        self.assertIn("set_option -use_ready_as_gpio 1", text)
        self.assertIn("set_option -use_done_as_gpio 1", text)
        self.assertIn("import_files -file", text)
        self.assertIn("run all", text)
        self.assertIn("{C:/build folder/gowin_project}", text)

    def test_program_command_uses_gowin_sram_mode(self) -> None:
        board = fpga.load_board("tang_primer_25k")
        command = fpga.program_command(
            Path("programmer_cli.exe"), board, Path("blink.fs"), "201745"
        )
        self.assertEqual(
            command,
            [
                "programmer_cli.exe",
                "--device",
                "GW5A-25A",
                "--run",
                "2",
                "--fsFile",
                "blink.fs",
                "--cable-index",
                "4",
                "--location",
                "201745",
            ],
        )

    def test_programmer_locations_are_filtered_and_sorted(self) -> None:
        output = (
            " Cable found:  USB Debugger A/0/201746/null (USB location:201746)\n"
            " Cable found:  Other Cable/0/10/null (USB location:10)\n"
            " Cable found:  USB Debugger A/1/0/null (USB location:201745)\n"
        )
        self.assertEqual(
            fpga._parse_programmer_locations(output, "USB Debugger A"),
            ["201745", "201746"],
        )

    def test_program_command_uses_gowin_flash_verify_mode(self) -> None:
        board = fpga.load_board("tang_primer_25k")
        command = fpga.program_command(
            Path("programmer_cli.exe"), board, Path("blink.fs"), "201745", flash=True
        )
        self.assertEqual(command[command.index("--run") + 1], "54")
        self.assertEqual(command[command.index("--fsFile") + 1], "blink.fs")

    def test_programmer_output_is_streamed_and_logged(self) -> None:
        class Output(io.StringIO):
            def __init__(self) -> None:
                super().__init__()
                self.received = threading.Event()

            def write(self, text: str) -> int:
                result = super().write(text)
                if "progress" in self.getvalue():
                    self.received.set()
                return result

        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "program.log"
            release = Path(directory) / "release"
            script = (
                "import pathlib,sys,time; "
                "print('progress', flush=True); "
                "p=pathlib.Path(sys.argv[1]); "
                "exec('while not p.exists():\\n time.sleep(0.01)'); "
                "print('finished', flush=True)"
            )
            output = Output()
            result = []
            with contextlib.redirect_stdout(output):
                worker = threading.Thread(target=lambda: result.append(
                    fpga._run_programmer([sys.executable, "-c", script, str(release)], Path(directory), log)
                ))
                worker.start()
                try:
                    self.assertTrue(output.received.wait(5), "progress was not displayed while running")
                    self.assertTrue(worker.is_alive())
                finally:
                    release.touch()
                    worker.join(5)
            self.assertEqual(result, [0])
            self.assertIn("progress", log.read_text(encoding="utf-8"))
            self.assertIn("finished", output.getvalue())

    def test_programmer_deduplicates_console_progress_and_appends_newline(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "program.log"
            script = (
                "import sys; "
                "sys.stdout.write('step 1\\nstep 1\\nstep 1\\ndone'); "
                "sys.stdout.flush()"
            )
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                returncode = fpga._run_programmer(
                    [sys.executable, "-c", script], Path(directory), log
                )
            self.assertEqual(returncode, 0)
            self.assertEqual(output.getvalue(), "step 1\ndone\n")
            self.assertEqual(log.read_text(encoding="utf-8").count("step 1"), 3)

    def test_flash_programming_rejects_unsupported_board(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.make_project(root)
            design = fpga.get_design("001_test", root)
            board = fpga.load_board(design.board_name, root)
            build_dir = root / "build"
            bitstream = build_dir / design.name / f"{design.name}.fs"
            bitstream.parent.mkdir(parents=True)
            bitstream.write_text("dummy", encoding="utf-8")
            args = argparse.Namespace(design=design.name, flash=True)
            with (
                mock.patch.object(fpga, "get_design", return_value=design),
                mock.patch.object(fpga, "load_board", return_value=board),
                mock.patch.object(fpga, "BUILD_DIR", build_dir),
            ):
                with self.assertRaisesRegex(
                    fpga.FpgaError, "Flash programming is not supported"
                ):
                    fpga.command_program(args)

    def test_targeted_clean_preserves_other_designs(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            build = Path(directory) / "build"
            first = build / "001_first"
            second = build / "002_second"
            first.mkdir(parents=True)
            second.mkdir()
            (first / "result.fs").touch()
            (second / "result.fs").touch()
            os.chmod(first / "result.fs", stat.S_IREAD)
            removed = fpga.clean_outputs(build, "001_first", False)
            self.assertEqual(removed, [first.resolve()])
            self.assertFalse(first.exists())
            self.assertTrue(second.exists())

    def test_clean_all_recreates_build_marker(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            build = Path(directory) / "build"
            (build / "001_first").mkdir(parents=True)
            fpga.clean_outputs(build, None, True)
            self.assertTrue((build / ".gitkeep").is_file())


if __name__ == "__main__":
    unittest.main()
